[CmdletBinding()]
param(
    [string]$Adb = $env:ADB,
    [int]$Port = 12345,
    [Alias('Command')][string[]]$Execute = @(),
    [int]$MaxBoots = 16
)

# PH1M temporary root shell over an ADB-forwarded loopback TCP bridge.
# Default: clean reboot + exploit + `adb forward tcp:Port tcp:Port` + interactive
# root shell through the device's `nc`.
# With -Execute: runs all supplied commands in ONE root shell session and prints
# their combined output. The bridge/root holder stays alive until reboot.
$ErrorActionPreference = 'Stop'
$Project = Split-Path -Parent $MyInvocation.MyCommand.Path
$Orch = Join-Path $Project 'ph1m_root.ps1'
if (-not $Adb) {
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { $Adb = $cmd.Source }
    elseif (Test-Path 'C:\Program Files\Unity\Hub\Editor\6000.3.27f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK\platform-tools\adb.exe') {
        $Adb = 'C:\Program Files\Unity\Hub\Editor\6000.3.27f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK\platform-tools\adb.exe'
    } else { throw 'adb not found. Set $env:ADB or pass -Adb.' }
}
if ($Port -lt 1024 -or $Port -gt 65535) { throw 'Port must be 1024..65535' }
if (-not (Test-Path -LiteralPath $Orch)) { throw "Missing orchestrator: $Orch" }

Write-Host "[*] Starting PH1M root bridge on device loopback port $Port (fresh boot, max $MaxBoots attempts)..."
& $Orch -Command "--bridge $Port" -Adb $Adb -MaxBoots $MaxBoots 2>&1 | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) { throw "Orchestrator failed with exit code $LASTEXITCODE" }

& $Adb forward --remove "tcp:$Port" 2>$null | Out-Null
$fwd = & $Adb forward "tcp:$Port" "tcp:$Port" 2>&1
if ($LASTEXITCODE -ne 0) { throw "adb forward failed: $fwd" }
Write-Host "[+] adb forward tcp:$Port tcp:$Port active"

function Invoke-RootSession([string[]]$Commands) {
    $client = New-Object System.Net.Sockets.TcpClient
    $iar = $client.BeginConnect('127.0.0.1', $Port, $null, $null)
    if (-not $iar.AsyncWaitHandle.WaitOne(5000)) { throw "Cannot connect to forwarded root bridge on 127.0.0.1:$Port" }
    $client.EndConnect($iar)
    $stream = $client.GetStream()
    $stream.ReadTimeout = 1000
    $stream.WriteTimeout = 5000
    $marker = '__PH1M_DONE__'
    $payload = (($Commands -join "`n") + "`necho $marker`n")
    $bytes = [Text.Encoding]::UTF8.GetBytes($payload)
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
    $sb = New-Object Text.StringBuilder
    $buf = New-Object byte[] 8192
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        if ($stream.DataAvailable) {
            $n = $stream.Read($buf, 0, $buf.Length)
            if ($n -le 0) { break }
            [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $n))
            if ($sb.ToString() -match [regex]::Escape($marker)) { break }
        } else {
            Start-Sleep -Milliseconds 50
        }
    }
    try { $bye = [Text.Encoding]::ASCII.GetBytes("exit`n"); $stream.Write($bye, 0, $bye.Length); $stream.Flush() } catch {}
    $stream.Dispose()
    $client.Dispose()
    $out = $sb.ToString()
    # Drop echoed command/sentinel line if the channel happens to echo input.
    $idx = $out.IndexOf($marker, [StringComparison]::Ordinal)
    if ($idx -ge 0) { $out = $out.Substring(0, $idx) }
    return $out
}

if ($Execute.Count -gt 0) {
    $out = Invoke-RootSession $Execute
    Write-Host '================ ROOT SHELL OUTPUT ================'
    Write-Host $out
    Write-Host '==================================================='
    Write-Host "[+] Commands ran in one normalized root shell session (uid=0, fresh cred slab)."
    Write-Host "[+] Bridge stays alive on 127.0.0.1:$Port while the holder lives; reboot to clean up."
} else {
    Write-Host "[*] Opening interactive root shell (type 'exit' to leave; holder/bridge stay alive)."
    Write-Host "[*] From another terminal you can also use: nc 127.0.0.1 $Port"
    & $Adb shell -t "nc 127.0.0.1 $Port"
    Write-Host "[+] Interactive bridge session ended. Reboot the TV to remove the temporary root."
}
