# 照片压缩 1.0.1 desktop wrappers

Both builds copy the repository's root `index.html` into the package at build time; it is the only maintained HTML source. The existing page processes images locally and its CSP blocks network resources. The wrappers restrict navigation; Windows additionally rejects external HTTP(S) resource requests. These protections depend on retaining the page's CSP and do not claim operating-system-level network isolation.

## macOS

Requires macOS Command Line Tools (Swift, macOS SDK, codesign, ditto). Run from the repository root:

```sh
bash desktop/macos/package.sh /tmp/PhotoSizeTool-1.0.1-macOS-universal.zip
```

The ZIP contains `照片压缩.app`, with arm64 and x86_64 slices targeting macOS 12 or later. Signing defaults to ad hoc; set `MACOS_SIGNING_IDENTITY` to a codesign identity to sign with it. Ad hoc signing is not notarization and may trigger Gatekeeper on other machines. To check the packaged web view, extract the ZIP and run:

```sh
ditto -x -k /tmp/PhotoSizeTool-1.0.1-macOS-universal.zip /tmp/photo-macos-check
/tmp/photo-macos-check/照片压缩.app/Contents/MacOS/PhotoSizeTool --smoke-test
```

The smoke test exits 0 when the window and page titles match and the page and compression function load, and 1 on failure or timeout. It requires a graphical login session and does not exercise file selection or image compression.

## Windows

Requires Windows 11 x64, PowerShell 7, Visual Studio C++ Build Tools with the x64 toolchain, and access to NuGet. The x64 app uses the system Edge WebView2 Runtime. From the repository root:

```powershell
pwsh -File desktop/windows/package.ps1 -OutputZip "$env:TEMP\photo-windows.zip"
Expand-Archive "$env:TEMP\photo-windows.zip" -DestinationPath "$env:TEMP\photo-windows-check"
$p = Start-Process "$env:TEMP\photo-windows-check\照片压缩.exe" -ArgumentList '--smoke-test' -PassThru -Wait
if ($p.ExitCode -ne 0) { throw "Smoke test failed: $($p.ExitCode)" }
```

Keep the executable, WebView2 loader and `wwwroot` together. The smoke test checks the window title, JPEG output dimensions and size, and a saved file. Run `tests/windows-footprint.ps1` with `-CandidateZip` to check archive size and measure idle private bytes against the v1.0.0 release on the same Windows host.
