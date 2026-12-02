param(
    [string]$Device = "fenix847mm",
    [switch]$Export,
    [switch]$ListDevices,
    [switch]$Simulator
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

function Get-ConnectIqSdk {
    $roots = @(
        (Join-Path $env:APPDATA "Garmin\ConnectIQ\Sdks"),
        (Join-Path $env:LOCALAPPDATA "Garmin\ConnectIQ\Sdks")
    )
    $found = @()
    foreach ($root in $roots) {
        if (-not (Test-Path $root)) { continue }
        $found += Get-ChildItem -Path $root -Directory -ErrorAction SilentlyContinue
    }
    foreach ($dir in ($found | Sort-Object Name -Descending)) {
        $candidate = Join-Path $dir.FullName "bin\monkeyc.bat"
        if (Test-Path $candidate) { return $candidate }
        $exe = Join-Path $dir.FullName "bin\monkeyc.exe"
        if (Test-Path $exe) { return $exe }
    }
    $cmd = Get-Command monkeyc -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-DeviceNames {
    $roots = @(
        (Join-Path $env:APPDATA "Garmin\ConnectIQ\Devices"),
        (Join-Path $env:LOCALAPPDATA "Garmin\ConnectIQ\Devices")
    )
    $names = @()
    foreach ($root in $roots) {
        if (-not (Test-Path $root)) { continue }
        $names += Get-ChildItem -Path $root -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
    }
    return $names | Sort-Object -Unique
}

if ($ListDevices) {
    $names = Get-DeviceNames
    if ($names.Count -eq 0) {
        Write-Host "No Connect IQ devices found. Install Connect IQ SDK 9.3 or newer, then download devices in the SDK Manager."
        exit 1
    }
    $names | ForEach-Object { Write-Host $_ }
    exit 0
}

$monkeyc = Get-ConnectIqSdk
if (-not $monkeyc) {
    Write-Host "Connect IQ compiler not found."
    Write-Host "Install SDK 9.3 or newer from https://developer.garmin.com/connect-iq/sdk/"
    Write-Host "Then run this script again."
    exit 1
}

$key = Join-Path $PSScriptRoot "developer_key.der"
if (-not (Test-Path $key)) {
    $openssl = Get-Command openssl -ErrorAction SilentlyContinue
    if (-not $openssl) {
        Write-Host "No developer_key.der in this folder, and openssl is not on PATH."
        Write-Host "In the Monkey C extension run: Monkey C: Generate Developer Key"
        Write-Host "Put the .der file here and name it developer_key.der"
        exit 1
    }
    $pem = Join-Path $PSScriptRoot "developer_key.pem"
    & openssl genrsa -out $pem 2048
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & openssl pkcs8 -topk8 -nocrypt -outform DER -in $pem -out $key
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Created developer_key.der. Keep this file. Apps you sideload are signed with it."
}

New-Item -ItemType Directory -Force -Path (Join-Path $PSScriptRoot "bin") | Out-Null

if ($Export) {
    $out = Join-Path $PSScriptRoot "bin\GrokTalk.iq"
    & $monkeyc -f monkey.jungle -o $out -y $key -e -w
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "Package: $out"
    exit 0
}

$outDir = Join-Path $PSScriptRoot "bin\$Device"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$out = Join-Path $outDir "GrokTalk.prg"
& $monkeyc -f monkey.jungle -o $out -y $key -d $Device -w
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "Built $out"
Write-Host "Sideload: copy GrokTalk.prg to GARMIN\APPS\ on the watch."
Write-Host "This build is for '$Device'. For another watch: .\build.ps1 -Device <id>"
Write-Host "Device ids: .\build.ps1 -ListDevices"

if ($Simulator) {
    $monkeydo = Join-Path (Split-Path $monkeyc -Parent) "monkeydo.bat"
    if (-not (Test-Path $monkeydo)) {
        $monkeydo = Join-Path (Split-Path $monkeyc -Parent) "monkeydo.exe"
    }
    if (-not (Test-Path $monkeydo)) {
        Write-Host "monkeydo was not next to the compiler. Open the simulator from the SDK Manager."
        exit 0
    }
    & $monkeydo $out $Device
}
