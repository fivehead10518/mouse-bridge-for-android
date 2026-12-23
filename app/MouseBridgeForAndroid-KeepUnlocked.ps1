# Mouse Bridge for Android - optional: keep the device unlocked while it is near this PC
#
# Android's "Extend Unlock" (Smart Lock) keeps a device unlocked while a trusted Bluetooth device is connected.
# A PC is only connected while some Bluetooth service uses the link; otherwise Android drops it after ~15 s.
# This helper keeps the link in use: it opens the device's standard file-transfer channel (OBEX Object Push)
# and holds it open without sending anything, and reconnects after the link drops (out of range, Bluetooth off).
# No app on the device, no audio routing, no notification on the device.
#
# Setup once on the device: pair it with this PC via Bluetooth, then add the PC under
#   Settings > Security & privacy > More security & privacy > Extend Unlock > Trusted devices.
# The device stays unlocked only after it was unlocked once (PIN after every restart, and after 4 hours).
#
# Started by MouseBridgeForAndroid.ps1 when this file is next to it (delete the file = feature off).
# Ends by itself when the Mouse Bridge ends. Device: the Bluetooth device whose name is the "Model" of the
# paired device in %APPDATA%\MouseBridgeForAndroid\settings.ini. Runs in Windows PowerShell 5.1 (WinRT).
param([int]$ParentPid = 0)
$ErrorActionPreference = 'Stop'
$cfgFile = Join-Path $env:APPDATA 'MouseBridgeForAndroid\settings.ini'
$logFile = Join-Path $env:LOCALAPPDATA 'MouseBridgeForAndroid\keep-unlocked.log'
$opp = [Guid]'00001105-0000-1000-8000-00805f9b34fb'           # OBEX Object Push

# Only for test runs: writes nothing unless the file log.on exists next to the log
function Write-Log([string]$m) {
    try {
        if (-not (Test-Path (Join-Path (Split-Path $logFile) 'log.on'))) { return }
        if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 200KB) { Remove-Item $logFile -Force }
        Add-Content $logFile ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $m) -Encoding UTF8
    } catch { }
}

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Devices.Bluetooth.BluetoothDevice, Windows.Devices.Bluetooth, ContentType = WindowsRuntime]
$null = [Windows.Devices.Bluetooth.Rfcomm.RfcommDeviceServicesResult, Windows.Devices.Bluetooth, ContentType = WindowsRuntime]
$null = [Windows.Devices.Enumeration.DeviceInformation, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
$null = [Windows.Devices.Enumeration.DeviceInformationCollection, Windows.Devices.Enumeration, ContentType = WindowsRuntime]
$null = [Windows.Networking.Sockets.StreamSocket, Windows.Networking.Sockets, ContentType = WindowsRuntime]
$methods = [System.WindowsRuntimeSystemExtensions].GetMethods()
$asTaskOp  = $methods | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
$asTaskAct = $methods | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } | Select-Object -First 1
function Wait-Op($op, [Type]$type, [int]$ms = 20000) {
    $t = $asTaskOp.MakeGenericMethod($type).Invoke($null, @($op))
    if (-not $t.Wait($ms)) { throw 'timeout' }
    $t.Result
}
function Wait-Act($a, [int]$ms = 20000) { $t = $asTaskAct.Invoke($null, @($a)); if (-not $t.Wait($ms)) { throw 'timeout' } }

function Get-Model {
    try { foreach ($l in Get-Content $cfgFile -Encoding UTF8) { if ($l -match '^\s*Model\s*=\s*(.+?)\s*$') { return $Matches[1] } } } catch { }
    return ''
}
function Test-Parent { if ($ParentPid -le 0) { return $true }; return [bool](Get-Process -Id $ParentPid -ErrorAction SilentlyContinue) }

# Paired Bluetooth device with this name (classic Bluetooth)
function Find-Device([string]$name) {
    $sel = [Windows.Devices.Bluetooth.BluetoothDevice]::GetDeviceSelectorFromPairingState($true)
    $all = Wait-Op ([Windows.Devices.Enumeration.DeviceInformation]::FindAllAsync($sel)) ([Windows.Devices.Enumeration.DeviceInformationCollection])
    foreach ($di in $all) {
        if ($di.Name -eq $name) {
            return Wait-Op ([Windows.Devices.Bluetooth.BluetoothDevice]::FromIdAsync($di.Id)) ([Windows.Devices.Bluetooth.BluetoothDevice])
        }
    }
    return $null
}

Write-Log 'Start'
$dev = $null; $sock = $null; $devName = ''; $lastState = ''
while (Test-Parent) {
    try {
        $model = Get-Model
        if (-not $model) { $state = 'no device paired in Mouse Bridge yet' }
        else {
            if (-not $dev -or $devName -ne $model) {
                if ($sock) { $sock.Dispose(); $sock = $null }
                if ($dev) { $dev.Dispose() }
                $dev = Find-Device $model; $devName = $model
            }
            if (-not $dev) { $state = "'$model' is not paired with this PC via Bluetooth" }
            elseif ($sock -and $dev.ConnectionStatus -eq 'Connected') { $state = "holding link to '$model'" }
            else {
                if ($sock) { $sock.Dispose(); $sock = $null }
                $res = Wait-Op ($dev.GetRfcommServicesForIdAsync(
                    [Windows.Devices.Bluetooth.Rfcomm.RfcommServiceId]::FromUuid($opp),
                    [Windows.Devices.Bluetooth.BluetoothCacheMode]::Uncached)) ([Windows.Devices.Bluetooth.Rfcomm.RfcommDeviceServicesResult])
                if ($res.Services.Count -eq 0) { $state = "'$model' not reachable ($($res.Error))" }
                else {
                    $svc = $res.Services[0]
                    $s = New-Object Windows.Networking.Sockets.StreamSocket
                    Wait-Act ($s.ConnectAsync($svc.ConnectionHostName, $svc.ConnectionServiceName,
                        [Windows.Networking.Sockets.SocketProtectionLevel]::BluetoothEncryptionAllowNullAuthentication))
                    $sock = $s
                    $state = "holding link to '$model'"
                }
            }
        }
    } catch {
        if ($sock) { try { $sock.Dispose() } catch { }; $sock = $null }
        $state = 'not connected: ' + $_.Exception.InnerException.Message + $_.Exception.Message
    }
    if ($state -ne $lastState) { Write-Log $state; $lastState = $state }
    # Holding: check every 10 s. Not connected: retry every 30 s (each try costs a short Bluetooth page).
    $wait = if ($sock) { 10 } else { 30 }
    for ($i = 0; $i -lt $wait -and (Test-Parent); $i++) { Start-Sleep -Seconds 1 }
}
if ($sock) { $sock.Dispose() }
if ($dev) { $dev.Dispose() }
Write-Log 'End'
