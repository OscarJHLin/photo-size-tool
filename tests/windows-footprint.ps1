param([Parameter(Mandatory = $true)][string]$CandidateZip)

$ErrorActionPreference = 'Stop'
$oldUrl = 'https://github.com/OscarJHLin/photo-size-tool/releases/download/v1.0.0/PhotoSizeTool-1.0.0-Windows-x64.zip'
$oldDigest = 'D105434E846B37FBF755ED22C86E32F87919EEB112AA8861FE585E0BFC5A21DD'
$root = Join-Path ([IO.Path]::GetTempPath()) ('photo-footprint-' + [guid]::NewGuid().ToString('N'))
$oldProfile = $env:WEBVIEW2_USER_DATA_FOLDER

function Get-PrivateBytes([int]$rootPid) {
    $rows = @(Get-CimInstance Win32_Process -Property ProcessId,ParentProcessId,Name)
    $ids = [Collections.Generic.HashSet[int]]::new()
    [void]$ids.Add($rootPid)
    do {
        $previous = $ids.Count
        foreach ($row in $rows) {
            if ($ids.Contains([int]$row.ParentProcessId)) {
                [void]$ids.Add([int]$row.ProcessId)
            }
        }
    } while ($ids.Count -gt $previous)
    $processes = @(Get-Process -Id @($ids) -ErrorAction SilentlyContinue)
    return @{
        App = (Get-Process -Id $rootPid).PrivateMemorySize64
        Tree = ($processes | Measure-Object PrivateMemorySize64 -Sum).Sum
        HasWebView = @($processes | Where-Object ProcessName -eq 'msedgewebview2').Count -gt 0
    }
}

function Measure-Idle([string]$archive, [string]$label) {
    $folder = Join-Path $root $label
    Expand-Archive -LiteralPath $archive -DestinationPath $folder
    $app = Get-ChildItem -Path $folder -Recurse -Filter '照片压缩.exe' | Select-Object -First 1
    if (-not $app) { throw "Executable missing in $label" }
    $env:WEBVIEW2_USER_DATA_FOLDER = Join-Path $root "$label-profile"
    $process = Start-Process -FilePath $app.FullName -PassThru
    try {
        $ready = $false
        for ($attempt = 0; $attempt -lt 25; $attempt++) {
            if ($process.HasExited) { throw "Early exit from $label" }
            $process.Refresh()
            if ($process.MainWindowTitle -eq '照片压缩' -and (Get-PrivateBytes $process.Id).HasWebView) {
                $ready = $true
                break
            }
            Start-Sleep -Milliseconds 500
        }
        if (-not $ready) { throw "Window or WebView2 process unavailable in $label" }
        Start-Sleep -Seconds 3
        $samples = @(1..3 | ForEach-Object {
            Get-PrivateBytes $process.Id
            Start-Sleep -Milliseconds 600
        })
        return @{
            archiveBytes = (Get-Item -LiteralPath $archive).Length
            appPrivateBytes = ($samples.App | Sort-Object)[1]
            treePrivateBytes = ($samples.Tree | Sort-Object)[1]
        }
    } finally {
        if (-not $process.HasExited) {
            [void]$process.CloseMainWindow()
            if (-not $process.WaitForExit(6000)) {
                Stop-Process -Id $process.Id -Force
            }
        }
    }
}

try {
    New-Item -ItemType Directory -Path $root | Out-Null
    $baseline = Join-Path $root 'baseline.zip'
    Invoke-WebRequest -Uri $oldUrl -OutFile $baseline -TimeoutSec 90
    if ((Get-FileHash -LiteralPath $baseline -Algorithm SHA256).Hash -ne $oldDigest) {
        throw 'v1.0.0 archive checksum mismatch'
    }
    if ((Get-Item -LiteralPath $CandidateZip).Length -ge 1MB) {
        throw 'Windows package should be smaller than 1 MiB'
    }
    $before = Measure-Idle $baseline 'baseline'
    $after = Measure-Idle $CandidateZip 'candidate'
    Write-Host ('FOOTPRINT_BASELINE ' + (ConvertTo-Json $before -Compress))
    Write-Host ('FOOTPRINT_CANDIDATE ' + (ConvertTo-Json $after -Compress))
    if ($after.appPrivateBytes -ge $before.appPrivateBytes) {
        throw 'New native host should allocate fewer idle private bytes than the old host'
    }
} finally {
    $env:WEBVIEW2_USER_DATA_FOLDER = $oldProfile
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
