# Prueft die Portsuche der Bridge deterministisch (ohne Tablet): kompiliert den C#-Teil der angegebenen Fassung und ruft
# ScanForPort direkt auf. A: unerreichbare Adresse (wie Tablet-WLAN aus) darf den Suchlauf nicht verbrauchen.
# B: direkt danach erreichbare Adresse (hier der PC selbst) -> es muss wirklich gesucht werden. C: 10,5 s spaeter in der
# schnellen Phase nach einem Ausfall -> wieder suchen. adb wird dabei nicht aufgerufen (Programmordner nicht gesetzt).
param([string]$Script, [string]$Label)
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
$code = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$code' }, $true).Right.Expression.Value
$tf = Join-Path (Split-Path $Script) 'Tunnel.cs'; $tun = if (Test-Path $tf) { Get-Content -Raw -Encoding UTF8 $tf } else { '' }      # ab 1.1.0
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing, System.Core, System.Security -Language CSharp -TypeDefinition ($code + "`n" + (Get-Content -Raw (Join-Path (Split-Path $Script) 'MouseBridgeForAndroid-EdgeBar.cs')) + "`n" + $tun)
$t = [MouseBridgeForAndroid]; $bf = [Reflection.BindingFlags]'NonPublic,Static'
$scan = $t.GetMethod('ScanForPort', $bf); $f = { param($n) $t.GetField($n, $bf) }
$clock = (& $f 'clock').GetValue($null)
(& $f 'fastRetryUntil').SetValue($null, [long]($clock.ElapsedMilliseconds + 300000))   # schnelle Phase nach einem Ausfall
(& $f 'lastScanMs').SetValue($null, [long]-1000000)
function Run($ip) { $sw = [Diagnostics.Stopwatch]::StartNew(); [void]$scan.Invoke($null, @($ip)); [math]::Round($sw.Elapsed.TotalSeconds, 1) }
# D: Ping wirft eine Ausnahme (so verhaelt sich Windows ohne eigenes Netz) -> darf die Suche nicht abbrechen
$dErr = $null; try { [void]$scan.Invoke($null, @('kein-netz.invalid')) } catch { $dErr = $_.Exception.InnerException.Message }
$a = Run '192.0.2.1'; $lastA = (& $f 'lastScanMs').GetValue($null)
$consumed = $lastA -gt -1000000
$b = Run '127.0.0.1'
Start-Sleep -Milliseconds 10500
$c = Run '127.0.0.1'
"[$Label] A unerreichbar: $a s, Suchlauf verbraucht=$consumed (Soll nein) | B direkt danach erreichbar: $b s ($(if ($b -ge 1) { 'gesucht' } else { 'NICHT gesucht' })) | C nach 10,5 s: $c s ($(if ($c -ge 1) { 'gesucht' } else { 'NICHT gesucht' }))"
"[$Label] D Ping-Ausnahme: $(if ($dErr) { 'Suche bricht ab - ' + $dErr } else { 'abgefangen' })"
$ok = -not $consumed -and $b -ge 1 -and $c -ge 1 -and -not $dErr
"[$Label] Ergebnis: $(if ($ok) { 'bestanden' } else { 'DURCHGEFALLEN' })"
