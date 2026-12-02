param([Parameter(Mandatory = $true)][string]$OutputZip)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$output = [System.IO.Path]::GetFullPath($OutputZip)
if (Test-Path -LiteralPath $output) { throw "Output already exists: $output" }
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('photo-windows-' + [guid]::NewGuid().ToString('N'))
try {
    $publish = Join-Path $work 'publish'
    $artifacts = Join-Path $work 'artifacts'
    $packages = Join-Path $work 'packages'
    New-Item -ItemType Directory -Path $publish -Force | Out-Null
    dotnet publish (Join-Path $PSScriptRoot 'PhotoSizeTool.csproj') -c Release -r win-x64 --self-contained true --artifacts-path $artifacts "-p:RestorePackagesPath=$packages" -o $publish
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }
    if (-not (Test-Path -LiteralPath (Join-Path $publish '照片压缩.exe'))) { throw 'Published executable missing' }

    $redistributed = @('microsoft.netcore.app.runtime.win-x64', 'microsoft.windowsdesktop.app.runtime.win-x64', 'microsoft.web.webview2')
    foreach ($package in $redistributed) {
        $notices = @(Get-ChildItem -LiteralPath (Join-Path $packages $package) -Recurse -File |
            Where-Object { $_.Name -match '^(license|notice|third[-_ ]?party[-_ ]?notices?)(\.|$)' })
        if ($notices.Count -eq 0) { throw "Redistribution notices missing from $package" }
        $destination = Join-Path $publish "licenses/$package"
        New-Item -ItemType Directory -Path $destination -Force | Out-Null
        $notices | Copy-Item -Destination $destination
    }

    Compress-Archive -Path (Join-Path $publish '*') -DestinationPath $output
    Write-Host "Created $output"
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
