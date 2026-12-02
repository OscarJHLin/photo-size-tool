#define UNICODE
#define _UNICODE
#include <windows.h>
#include <commdlg.h>
#include <shlobj.h>
#include <shellapi.h>
#include <wrl.h>
#include <string>
#include <vector>
#include <fstream>
#include "WebView2.h"

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
static constexpr wchar_t kTitle[] = L"照片压缩";
static constexpr wchar_t kPage[] = L"https://app.photosizetool.invalid/index.html";
static HWND windowHandle;
static bool smoke = false, smokeScriptPassed = false, smokeDownloadPassed = false;
static std::wstring smokePath;
static ComPtr<ICoreWebView2Environment> environment;
static ComPtr<ICoreWebView2Controller> controller;
static ComPtr<ICoreWebView2> web;
static ComPtr<ICoreWebView2DownloadOperation> smokeDownload;
struct SaveRequest {
    ComPtr<ICoreWebView2DownloadStartingEventArgs> args;
    ComPtr<ICoreWebView2Deferral> deferral;
};

static void Finish(int code) { PostQuitMessage(code); }
static void Fail() {
    if (!smoke) MessageBoxW(windowHandle, L"无法启动 WebView2，请确认已安装 Microsoft Edge WebView2 Runtime。", kTitle, MB_OK | MB_ICONERROR);
    DestroyWindow(windowHandle);
    Finish(1);
}
static void SmokeDone() { if (smokeScriptPassed && smokeDownloadPassed) Finish(0); }
static bool ValidJpeg() {
    std::ifstream f(smokePath.c_str(), std::ios::binary | std::ios::ate);
    if (!f) return false;
    auto size = f.tellg();
    if (size < 4 || size > 100000) return false;
    f.seekg(0);
    std::vector<unsigned char> data(static_cast<size_t>(size));
    if (!f.read(reinterpret_cast<char*>(data.data()), static_cast<std::streamsize>(data.size()))) return false;
    return data[0] == 0xff && data[1] == 0xd8 && data[data.size()-2] == 0xff && data.back() == 0xd9;
}
static void Resize() {
    if (!controller) return;
    RECT bounds; GetClientRect(windowHandle, &bounds); controller->put_Bounds(bounds);
}
static const wchar_t* smokeScript = LR"JS(
(() => {
  (async () => {
    if (document.readyState !== 'complete' || document.title !== '照片压缩' ||
        !document.getElementById('file') || !document.getElementById('compress') ||
        typeof compressPhoto !== 'function') throw Error('page');
    const canvas = document.createElement('canvas'); canvas.width = 16; canvas.height = 12;
    const context = canvas.getContext('2d'); if (!context) throw Error('canvas');
    context.fillStyle = '#2388bb'; context.fillRect(0, 0, 16, 12);
    const png = await new Promise(resolve => canvas.toBlob(resolve, 'image/png'));
    if (!png || png.type !== 'image/png') throw Error('png');
    const url = URL.createObjectURL(png); let result;
    try {
      const image = new Image(); image.src = url; await image.decode();
      result = await compressPhoto(image, { minBytes: 1, maxBytes: 100000, width: 8, height: 6, allowResize: false });
    } finally { URL.revokeObjectURL(url); }
    const bytes = new Uint8Array(await result.blob.arrayBuffer());
    const decoded = await createImageBitmap(result.blob);
    const ok = result.blob.type.toLowerCase() === 'image/jpeg' && bytes.length > 3 && bytes.length <= 100000 &&
      bytes[0] === 255 && bytes[1] === 216 && bytes[bytes.length-2] === 255 && bytes[bytes.length-1] === 217 &&
      result.width === 8 && result.height === 6 && decoded.width === 8 && decoded.height === 6;
    decoded.close(); if (!ok) throw Error('jpeg');
    const link = document.createElement('a'); link.href = URL.createObjectURL(result.blob);
    link.download = 'smoke.jpg'; document.body.appendChild(link); link.click(); link.remove();
    window.chrome.webview.postMessage('pass');
  })().catch(() => window.chrome.webview.postMessage('fail'));
})()
)JS";

static HRESULT Configure() {
    ComPtr<ICoreWebView2_3> web3;
    ComPtr<ICoreWebView2_4> web4;
    ComPtr<ICoreWebView2Settings> settings;
    HRESULT hr;
#define CHECK(call) do { hr = (call); if (FAILED(hr)) return hr; } while (0)
    CHECK(web.As(&web3)); CHECK(web.As(&web4));
    CHECK(web3->SetVirtualHostNameToFolderMapping(L"app.photosizetool.invalid", L"wwwroot", COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY));
    CHECK(web->get_Settings(&settings)); CHECK(settings->put_AreDevToolsEnabled(FALSE));
    EventRegistrationToken token;
    CHECK(web->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>([](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* e) -> HRESULT {
        LPWSTR uri = nullptr; HRESULT h = e->get_Uri(&uri); if (FAILED(h)) return h;
        bool allowed = uri && wcscmp(uri, kPage) == 0; CoTaskMemFree(uri); return e->put_Cancel(!allowed);
    }).Get(), &token));
    CHECK(web->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>([](ICoreWebView2*, ICoreWebView2NewWindowRequestedEventArgs* e) -> HRESULT { return e->put_Handled(TRUE); }).Get(), &token));
    CHECK(web->AddWebResourceRequestedFilter(L"http://*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL));
    CHECK(web->AddWebResourceRequestedFilter(L"https://*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL));
    CHECK(web->add_WebResourceRequested(Callback<ICoreWebView2WebResourceRequestedEventHandler>([](ICoreWebView2*, ICoreWebView2WebResourceRequestedEventArgs* e) -> HRESULT {
        ComPtr<ICoreWebView2WebResourceRequest> request; LPWSTR uri = nullptr;
        HRESULT h = e->get_Request(&request); if (FAILED(h)) return h;
        h = request->get_Uri(&uri); if (FAILED(h)) return h;
        bool allowed = uri && wcscmp(uri, kPage) == 0; CoTaskMemFree(uri);
        if (allowed) return S_OK;
        ComPtr<ICoreWebView2WebResourceResponse> response;
        h = environment->CreateWebResourceResponse(nullptr, 403, L"Forbidden", L"", &response);
        return FAILED(h) ? h : e->put_Response(response.Get());
    }).Get(), &token));
    CHECK(web4->add_DownloadStarting(Callback<ICoreWebView2DownloadStartingEventHandler>([](ICoreWebView2*, ICoreWebView2DownloadStartingEventArgs* e) -> HRESULT {
        ComPtr<ICoreWebView2DownloadOperation> op; LPWSTR uri = nullptr;
        if (FAILED(e->get_DownloadOperation(&op)) || FAILED(op->get_Uri(&uri))) return e->put_Cancel(TRUE);
        bool blob = uri && _wcsnicmp(uri, L"blob:", 5) == 0; CoTaskMemFree(uri);
        if (!blob) return e->put_Cancel(TRUE);
        if (FAILED(e->put_Handled(TRUE))) return e->put_Cancel(TRUE);
        if (smoke) {
            if (smokeDownload || smokePath.empty()) return e->put_Cancel(TRUE);
            smokeDownload = op; EventRegistrationToken t;
            HRESULT h = op->add_StateChanged(Callback<ICoreWebView2StateChangedEventHandler>([](ICoreWebView2DownloadOperation* sender, IUnknown*) -> HRESULT {
                COREWEBVIEW2_DOWNLOAD_STATE state;
                if (FAILED(sender->get_State(&state))) { Finish(1); return S_OK; }
                if (state == COREWEBVIEW2_DOWNLOAD_STATE_COMPLETED) { smokeDownloadPassed = ValidJpeg(); if (!smokeDownloadPassed) Finish(1); else SmokeDone(); }
                else if (state == COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED) Finish(1);
                return S_OK;
            }).Get(), &t);
            if (FAILED(h) || FAILED(e->put_ResultFilePath(smokePath.c_str()))) { Finish(1); return e->put_Cancel(TRUE); }
            return S_OK;
        }
        auto request = new SaveRequest;
        request->args = e;
        if (FAILED(e->GetDeferral(&request->deferral))) { delete request; return e->put_Cancel(TRUE); }
        if (!PostMessageW(windowHandle, WM_APP + 1, 0, reinterpret_cast<LPARAM>(request))) {
            e->put_Cancel(TRUE); request->deferral->Complete(); delete request;
        }
        return S_OK;
    }).Get(), &token));
    CHECK(web->add_WebMessageReceived(Callback<ICoreWebView2WebMessageReceivedEventHandler>([](ICoreWebView2*, ICoreWebView2WebMessageReceivedEventArgs* e) -> HRESULT {
        if (!smoke) return S_OK;
        LPWSTR message = nullptr; if (FAILED(e->TryGetWebMessageAsString(&message))) { Finish(1); return S_OK; }
        smokeScriptPassed = message && wcscmp(message, L"pass") == 0; CoTaskMemFree(message);
        if (!smokeScriptPassed) Finish(1); else SmokeDone(); return S_OK;
    }).Get(), &token));
    CHECK(web->add_NavigationCompleted(Callback<ICoreWebView2NavigationCompletedEventHandler>([](ICoreWebView2* sender, ICoreWebView2NavigationCompletedEventArgs* e) -> HRESULT {
        BOOL success = FALSE; if (FAILED(e->get_IsSuccess(&success)) || !success) { if (smoke) Finish(1); return S_OK; }
        if (smoke && FAILED(sender->ExecuteScript(smokeScript, nullptr))) Finish(1);
        return S_OK;
    }).Get(), &token));
    CHECK(web->Navigate(kPage));
#undef CHECK
    return S_OK;
}
static LRESULT CALLBACK WindowProc(HWND h, UINT msg, WPARAM w, LPARAM l) {
    switch (msg) {
    case WM_SIZE: Resize(); return 0;
    case WM_APP + 1: {
        auto request = reinterpret_cast<SaveRequest*>(l);
        wchar_t file[32768] = L"照片-压缩.jpg"; LPWSTR suggested = nullptr;
        if (SUCCEEDED(request->args->get_ResultFilePath(&suggested)) && suggested) {
            const wchar_t* name = wcsrchr(suggested, L'\\');
            if (name && name[1]) wcsncpy_s(file, name + 1, _TRUNCATE);
        }
        CoTaskMemFree(suggested);
        OPENFILENAMEW dialog{}; dialog.lStructSize = sizeof(dialog); dialog.hwndOwner = h;
        dialog.lpstrFilter = L"JPEG 图片 (*.jpg)\0*.jpg\0所有文件 (*.*)\0*.*\0\0";
        dialog.lpstrFile = file; dialog.nMaxFile = _countof(file); dialog.lpstrDefExt = L"jpg";
        dialog.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
        if (!GetSaveFileNameW(&dialog) || FAILED(request->args->put_ResultFilePath(file))) request->args->put_Cancel(TRUE);
        request->deferral->Complete(); delete request; return 0;
    }
    case WM_TIMER: if (smoke) Finish(1); return 0;
    case WM_DESTROY: Finish(smoke ? 1 : 0); return 0;
    }
    return DefWindowProcW(h, msg, w, l);
}
int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int show) {
    int argc = 0; LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (argv) { for (int i = 1; i < argc; ++i) if (wcscmp(argv[i], L"--smoke-test") == 0) smoke = true; LocalFree(argv); }
    if (FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
    WNDCLASSW wc{}; wc.lpfnWndProc = WindowProc; wc.hInstance = instance; wc.lpszClassName = L"PhotoCompressionWindow"; wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    if (!RegisterClassW(&wc)) { CoUninitialize(); return 1; }
    windowHandle = CreateWindowExW(0, wc.lpszClassName, kTitle, WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 1000, 760, nullptr, nullptr, instance, nullptr);
    if (!windowHandle) { CoUninitialize(); return 1; }
    ShowWindow(windowHandle, show); UpdateWindow(windowHandle);
    if (smoke) {
        wchar_t dir[MAX_PATH], path[MAX_PATH];
        if (!GetTempPathW(MAX_PATH, dir) || !GetTempFileNameW(dir, L"pcs", 0, path)) { DestroyWindow(windowHandle); CoUninitialize(); return 1; }
        smokePath = path; DeleteFileW(path); SetTimer(windowHandle, 1, 20000, nullptr);
        wchar_t title[32]; GetWindowTextW(windowHandle, title, _countof(title));
        if (wcscmp(title, kTitle) != 0) { DestroyWindow(windowHandle); CoUninitialize(); return 1; }
    }
    PWSTR local = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) { Fail(); }
    else {
        std::wstring userData = std::wstring(local) + L"\\PhotoCompression\\WebView2"; CoTaskMemFree(local);
        HRESULT h = CreateCoreWebView2EnvironmentWithOptions(nullptr, userData.c_str(), nullptr,
            Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>([](HRESULT result, ICoreWebView2Environment* env) -> HRESULT {
                if (FAILED(result) || !env) { Fail(); return S_OK; }
                environment = env;
                HRESULT h = env->CreateCoreWebView2Controller(windowHandle,
                    Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>([](HRESULT result, ICoreWebView2Controller* c) -> HRESULT {
                        if (FAILED(result) || !c) { Fail(); return S_OK; }
                        controller = c;
                        if (FAILED(controller->get_CoreWebView2(&web))) { Fail(); return S_OK; }
                        Resize(); if (FAILED(Configure())) Fail(); return S_OK;
                    }).Get());
                if (FAILED(h)) Fail(); return S_OK;
            }).Get());
        if (FAILED(h)) Fail();
    }
    MSG msg; int status;
    while ((status = GetMessageW(&msg, nullptr, 0, 0)) > 0) { TranslateMessage(&msg); DispatchMessageW(&msg); }
    int result = status < 0 ? 1 : static_cast<int>(msg.wParam);
    if (controller) controller->Close(); smokeDownload.Reset(); web.Reset(); controller.Reset(); environment.Reset();
    if (!smokePath.empty()) DeleteFileW(smokePath.c_str());
    CoUninitialize(); return result;
}
