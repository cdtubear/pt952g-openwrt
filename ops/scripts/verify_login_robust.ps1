param([string]$Port = 'COM16', [string]$Pass = 'password')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 200
$m.DtrEnable = $false
$m.RtsEnable = $false
$m.Open()
function ReadUntil($pattern, $maxMs) {
  $sb = New-Object System.Text.StringBuilder
  $end = (Get-Date).AddMilliseconds($maxMs)
  while ((Get-Date) -lt $end) {
    try { $n = $m.BytesToRead; if ($n -gt 0) { $b = New-Object byte[] $n; $r = $m.Read($b,0,$n); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) } } catch {}
    $s = $sb.ToString()
    if ($s -match $pattern) { return $s }
    Start-Sleep -Milliseconds 20
  }
  return $sb.ToString()
}
$cr = [char]13
# wake up
$m.Write("$cr"); Start-Sleep -Milliseconds 300
[void](ReadUntil('login:', 2000))
$m.Write("root$cr")
$o1 = ReadUntil('Password:', 2000)
Write-Output ('AFTER_USER: ' + ($o1 -replace $cr,''))
Start-Sleep -Milliseconds 200
$m.Write("$Pass$cr")
$o2 = ReadUntil('[#\$] ', 3000)
Write-Output ('AFTER_PASS: ' + ($o2 -replace $cr,''))
$m.Write("echo LOGIN_VERIFIED$cr"); Start-Sleep -Milliseconds 500
$o3 = ReadUntil('LOGIN_VERIFIED', 1500)
Write-Output ('VERIFY: ' + ($o3 -replace $cr,''))
$m.Close()
