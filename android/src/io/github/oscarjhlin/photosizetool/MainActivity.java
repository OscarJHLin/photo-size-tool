package io.github.oscarjhlin.photosizetool;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.util.Log;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.view.WindowInsets;
import android.widget.Toast;
import java.io.ByteArrayInputStream;
import java.io.OutputStream;
import java.util.Locale;

public final class MainActivity extends Activity {
    private static final int PICK_IMAGE = 1;
    private static final int SAVE_IMAGE = 2;
    private static final String PAGE = "file:///android_asset/index.html";
    private WebView webView;
    private ValueCallback<Uri[]> fileCallback;
    private byte[] pendingJpeg;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        webView = new WebView(this);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(true);
        settings.setAllowFileAccessFromFileURLs(false);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setBlockNetworkLoads(true);
        webView.addJavascriptInterface(new SaveBridge(), "PhotoSizeAndroid");
        webView.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return true;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                String scheme = uri.getScheme();
                if (PAGE.equals(uri.toString()) && request.isForMainFrame()) {
                    try {
                        java.util.Map<String, String> headers = new java.util.HashMap<>();
                        headers.put("Content-Security-Policy", "default-src 'none'; img-src blob:; "
                                + "style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
                                + "base-uri 'none'; form-action 'none'; frame-src 'none'");
                        return new WebResourceResponse("text/html", "UTF-8", 200, "OK", headers,
                                getAssets().open("index.html"));
                    } catch (java.io.IOException e) {
                        Log.e("PhotoSizeTool", "Cannot read bundled page", e);
                    }
                }
                if ("content".equalsIgnoreCase(scheme)
                        || "blob".equalsIgnoreCase(scheme) || "data".equalsIgnoreCase(scheme)) return null;
                return new WebResourceResponse("text/plain", "UTF-8", 403, "Forbidden",
                        java.util.Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
            }
        });
        webView.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback,
                    FileChooserParams params) {
                if (fileCallback != null) fileCallback.onReceiveValue(null);
                fileCallback = callback;
                Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType("image/*");
                intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"image/jpeg", "image/png", "image/webp"});
                try {
                    startActivityForResult(intent, PICK_IMAGE);
                } catch (ActivityNotFoundException e) {
                    fileCallback = null;
                    callback.onReceiveValue(null);
                    toast("无法打开图片选择器");
                }
                return true;
            }
        });
        if (Build.VERSION.SDK_INT >= 35) {
            webView.setOnApplyWindowInsetsListener((view, insets) -> {
                android.graphics.Insets safeArea = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(safeArea.left, safeArea.top, safeArea.right, safeArea.bottom);
                return insets;
            });
        }
        setContentView(webView);
        webView.loadUrl(PAGE);
    }

    private final class SaveBridge {
        @JavascriptInterface public void saveJpeg(String suggestedFilename, String base64) {
            final byte[] jpeg;
            try {
                if (base64 == null || base64.isEmpty()) throw new IllegalArgumentException();
                jpeg = Base64.decode(base64, Base64.DEFAULT);
                if (jpeg.length < 4 || (jpeg[0] & 255) != 0xff || (jpeg[1] & 255) != 0xd8
                        || (jpeg[2] & 255) != 0xff)
                    throw new IllegalArgumentException();
            } catch (IllegalArgumentException e) {
                runOnUiThread(() -> toast("保存失败：图片数据无效"));
                return;
            }
            String name = safeFilename(suggestedFilename);
            runOnUiThread(() -> {
                if (pendingJpeg != null) { toast("请先完成当前保存"); return; }
                pendingJpeg = jpeg;
                Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType("image/jpeg");
                intent.putExtra(Intent.EXTRA_TITLE, name);
                try {
                    startActivityForResult(intent, SAVE_IMAGE);
                } catch (ActivityNotFoundException e) {
                    pendingJpeg = null;
                    toast("无法打开保存位置选择器");
                }
            });
        }
    }

    private static String safeFilename(String name) {
        if (name == null) name = "";
        name = name.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]", "_").trim();
        name = name.replaceAll("^\\.+", "");
        if (name.isEmpty()) name = "照片压缩";
        if (name.length() > 120) name = name.substring(0, 120);
        String lower = name.toLowerCase(Locale.ROOT);
        if (!lower.endsWith(".jpg") && !lower.endsWith(".jpeg")) name += ".jpg";
        return name;
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == PICK_IMAGE) {
            ValueCallback<Uri[]> callback = fileCallback;
            fileCallback = null;
            if (callback != null) callback.onReceiveValue(resultCode == RESULT_OK && data != null
                    && data.getData() != null ? new Uri[]{data.getData()} : null);
        } else if (requestCode == SAVE_IMAGE) {
            byte[] jpeg = pendingJpeg;
            pendingJpeg = null;
            if (jpeg == null) return;
            if (resultCode != RESULT_OK || data == null || data.getData() == null) {
                toast("已取消保存");
                return;
            }
            Uri uri = data.getData();
            new Thread(() -> {
                boolean success = false;
                try (OutputStream out = getContentResolver().openOutputStream(uri, "w")) {
                    if (out != null) { out.write(jpeg); out.flush(); success = true; }
                } catch (Exception e) { Log.e("PhotoSizeTool", "Cannot save image", e); }
                final boolean saved = success;
                runOnUiThread(() -> toast(saved ? "图片已保存" : "保存失败，请重试"));
            }).start();
        }
    }

    private void toast(String message) { Toast.makeText(this, message, Toast.LENGTH_SHORT).show(); }

    @Override protected void onDestroy() {
        if (fileCallback != null) { fileCallback.onReceiveValue(null); fileCallback = null; }
        webView.removeJavascriptInterface("PhotoSizeAndroid");
        webView.destroy();
        super.onDestroy();
    }
}
