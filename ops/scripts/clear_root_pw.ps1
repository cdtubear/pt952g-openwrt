param([string]$Port = 'COM16')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 200
$m.DtrEnable = $false
$m.RtsEnable = $false
$m.Open()
function ReadS($ms) {
  $sb = New-Object System.Text.StringBuilder
  $end = (Get-Date).AddMilliseconds($ms)
  while ((Get-Date) -lt $end) {
    try { $n = $m.BytesToRead; if ($n -gt 0) { $b = New-Object byte[] $n; $r = $m.Read($b,0,$n); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) } } catch {}
    Start-Sleep -Milliseconds 25
  }
  return $sb.ToString()
}
$cr = [char]13
[void](ReadS 200)
$m.Write("$cr"); Start-Sleep -Milliseconds 300; [void](ReadS 300)
# single-quoted sed: clear root password field -> root::0:99999:7:::
$cmd = 'sed -i ''s|^root:[^:]*:|root::|'' /etc/shadow' + $cr
$m.Write($cmd); Start-Sleep -Milliseconds 600
Write-Output ('SED: ' + ((ReadS 600) -replace $cr,''))
$m.Write("grep ^root /etc/shadow$cr"); Start-Sleep -Milliseconds 400
Write-Output ('SHADOW: ' + ((ReadS 400) -replace $cr,''))
$m.Write("/etc/init.d/dropbear restart$cr"); Start-Sleep -Milliseconds 800
Write-Output ('DROPBEAR: ' + ((ReadS 800) -replace $cr,''))
$m.Close()
