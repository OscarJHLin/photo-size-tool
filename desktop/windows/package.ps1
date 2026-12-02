param([Parameter(Mandatory = $true)][string]$OutputZip)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$output = [System.IO.Path]::GetFullPath($OutputZip)
if (Test-Path -LiteralPath $output) { throw "Output already exists: $output" }
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'vswhere.exe not found; install Visual Studio C++ build tools' }
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $vs) { throw 'Visual Studio C++ x64 build tools not found' }
$vcvars = Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
if (-not (Test-Path -LiteralPath $vcvars)) { throw 'vcvars64.bat not found' }
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('photo-windows-' + [guid]::NewGuid().ToString('N'))
try {
    $publish = Join-Path $work 'publish'
    $package = Join-Path $work 'webview2'
    New-Item -ItemType Directory -Path $publish, $package -Force | Out-Null
    $archive = Join-Path $work 'webview2.zip'
    Invoke-WebRequest -Uri 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.4370.26/microsoft.web.webview2.1.0.4370.26.nupkg' -OutFile $archive
    Expand-Archive -LiteralPath $archive -DestinationPath $package
    $native = Join-Path $package 'build/native'
    $loader = Join-Path $native 'x64/WebView2Loader.dll'
    $library = Join-Path $native 'x64/WebView2Loader.dll.lib'
    if (-not (Test-Path -LiteralPath $library)) { $library = Join-Path $native 'x64/WebView2Loader.lib' }
    if (-not (Test-Path -LiteralPath $loader) -or -not (Test-Path -LiteralPath $library)) { throw 'WebView2 x64 loader or import library missing' }
    $signature = Get-AuthenticodeSignature -LiteralPath $loader
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Microsoft') { throw 'WebView2Loader.dll does not have a valid Microsoft signature' }
    $exe = Join-Path $work 'photo-compression.exe'
    $res = Join-Path $work 'version.res'
    $obj = Join-Path $work 'main.obj'
    $build = Join-Path $work 'build.cmd'
    @"
@echo off
chcp 65001 >nul
call "$vcvars" >nul
if errorlevel 1 exit /b 1
rc.exe /nologo /fo "$res" "$PSScriptRoot\version.rc"
if errorlevel 1 exit /b 1
cl.exe /nologo /std:c++17 /EHsc /O1 /MT /utf-8 /I"$native\include" /Fo"$obj" "$PSScriptRoot\main.cpp" /link /SUBSYSTEM:WINDOWS /OUT:"$exe" "$res" "$library" user32.lib ole32.lib shell32.lib comdlg32.lib uuid.lib
exit /b %errorlevel%
"@ | Set-Content -LiteralPath $build -Encoding UTF8
    & $env:ComSpec /d /c $build
    if ($LASTEXITCODE -ne 0) { throw "Native build failed with exit code $LASTEXITCODE" }
    if (-not (Test-Path -LiteralPath $exe)) { throw 'Native executable missing' }
    Copy-Item -LiteralPath $exe -Destination (Join-Path $publish '照片压缩.exe')
    Copy-Item -LiteralPath $loader -Destination $publish
    New-Item -ItemType Directory -Path (Join-Path $publish 'wwwroot') | Out-Null
    Copy-Item -LiteralPath (Join-Path $root 'index.html') -Destination (Join-Path $publish 'wwwroot/index.html')
    $notices = @(Get-ChildItem -LiteralPath $package -Recurse -File | Where-Object { $_.Name -match '^(license|notice|third[-_ ]?party[-_ ]?notices?)(\.|$)' })
    if ($notices.Count -eq 0) { throw 'WebView2 redistribution notices missing' }
    $licenses = Join-Path $publish 'licenses/microsoft.web.webview2'
    New-Item -ItemType Directory -Path $licenses -Force | Out-Null
    foreach ($notice in $notices) { Copy-Item -LiteralPath $notice.FullName -Destination (Join-Path $licenses $notice.Name) -Force }
    Compress-Archive -Path (Join-Path $publish '*') -DestinationPath $output
    $size = (Get-Item -LiteralPath $output).Length
    if ($size -ge 1MB) { throw "Package exceeds 1 MiB: $size bytes ($output)" }
    Write-Host "Created $output ($size bytes)"
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
