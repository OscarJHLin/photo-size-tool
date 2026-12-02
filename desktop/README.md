# 轻便 1.0.1 desktop wrappers

Both builds copy the repository's root `index.html` into the package at build time; it is the only maintained HTML source. The existing page processes images locally and its CSP blocks network resources. The wrappers restrict navigation; Windows additionally rejects external HTTP(S) resource requests. These protections depend on retaining the page's CSP and do not claim operating-system-level network isolation.

## macOS

Requires macOS Command Line Tools (Swift, macOS SDK, codesign, ditto). Run from the repository root:

```sh
bash desktop/macos/package.sh /tmp/Qingbian-1.0.1-macOS-universal.zip
```

The ZIP contains `轻便.app`, with arm64 and x86_64 slices targeting macOS 12 or later. Signing defaults to ad hoc; set `MACOS_SIGNING_IDENTITY` to a codesign identity to sign with it. Ad hoc signing is not notarization and may trigger Gatekeeper on other machines. To check the packaged web view, extract the ZIP and run:

```sh
ditto -x -k /tmp/Qingbian-1.0.1-macOS-universal.zip /tmp/photo-macos-check
/tmp/photo-macos-check/轻便.app/Contents/MacOS/PhotoSizeTool --smoke-test
```

The smoke test exits 0 when the window and page titles match and the page and compression function load, and 1 on failure or timeout. It requires a graphical login session and does not exercise file selection or image compression.

## Windows

Requires Windows 11 x64, PowerShell 7 (`pwsh`), .NET 10 SDK, NuGet access for restore, and Microsoft Edge WebView2 Runtime. The published application is x64 self-contained for .NET; the WebView2 Runtime remains a separate prerequisite. From the repository root:

```powershell
pwsh -File desktop/windows/package.ps1 -OutputZip "$env:TEMP\Qingbian-1.0.1-Windows-x64.zip"
Expand-Archive "$env:TEMP\Qingbian-1.0.1-Windows-x64.zip" -DestinationPath "$env:TEMP\photo-windows-check"
$p = Start-Process -FilePath "$env:TEMP\photo-windows-check\轻便.exe" -ArgumentList '--smoke-test' -PassThru -Wait
if ($p.ExitCode -ne 0) { throw "Smoke test failed: $($p.ExitCode)" }
```

The ZIP root contains `轻便.exe`, its runtime files, and `wwwroot/index.html`. Keep them together. The smoke test needs an interactive desktop and the WebView2 Runtime; it checks both titles and compresses a synthetic image to JPEG, including its signature, MIME type, dimensions and byte size; it does not exercise the file picker or download. Both scripts refuse to overwrite an existing output ZIP.
