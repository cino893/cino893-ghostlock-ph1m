[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Command,
    [string]$Adb = $env:ADB,
    [int]$MaxBoots = 16
)

# Single entry point for PH1M temporary root.
# Each attempt starts from a clean reboot. A failed plain-owner attempt may reset
# the TV; the wrapper waits for recovery and retries the whole sequence.
$ErrorActionPreference = 'Stop'
$Project = Split-Path -Parent $MyInvocation.MyCommand.Path
$Worker = Join-Path $Project 'ph1m_root_once.ps1'
if (-not $Adb) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { $Adb = $cmd.Source }
    elseif (Test-Path 'C:\Program Files\Unity\Hub\Editor\6000.3.27f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK\platform-tools\adb.exe') {
        $Adb = 'C:\Program Files\Unity\Hub\Editor\6000.3.27f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK\platform-tools\adb.exe'
    } else { throw 'adb not found. Set $env:ADB or pass -Adb.' }
}
if (-not (Test-Path -LiteralPath $Worker)) { throw "Missing worker: $Worker" }
$pwsh = Join-Path $PSHOME 'pwsh.exe'
if (-not (Test-Path -LiteralPath $pwsh)) { $pwsh = 'pwsh.exe' }

function Wait-Online([int]$TimeoutSec = 120) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        $d = & $Adb devices 2>$null
        if ($d | Select-String '^\S+\s+device($|\s)') { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

for ($attempt = 1; $attempt -le $MaxBoots; $attempt++) {
    Write-Host "================ PH1M root: boot attempt $attempt/$MaxBoots ================"
    & $pwsh -NoProfile -File $Worker -Command $Command -Adb $Adb 2>&1 | ForEach-Object { Write-Host $_ }
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Host "[+] SUCCESS on boot attempt $attempt"
        exit 0
    }
    Write-Host "[!] Attempt $attempt failed (exit $code). Waiting for TV recovery before next clean boot..."
    if (-not (Wait-Online 120)) { Write-Host '[!] TV still offline after 120s' }
    Start-Sleep -Seconds 3
}
Write-Error "PH1M root failed after $MaxBoots clean boot attempts"
exit 1
