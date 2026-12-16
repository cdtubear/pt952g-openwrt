param([string]$Port = 'COM16', [string]$Pass = 'password')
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
    Start-Sleep -Milliseconds 20
  }
  return $sb.ToString()
}
$cr = [char]13
[void](ReadS 200)
$m.Write("$cr"); Start-Sleep -Milliseconds 300; [void](ReadS 300)
$m.Write("passwd root$cr"); Start-Sleep -Milliseconds 500
Write-Output ('P1: ' + ((ReadS 400) -replace $cr,''))
# send password repeatedly; passwd may re-prompt on "too weak"
for ($i=0; $i -lt 6; $i++) {
  $m.Write("$Pass$cr")
  Start-Sleep -Milliseconds 500
  $o = ReadS 400
  Write-Output ("S$i : " + ($o -replace $cr,''))
  if ($o -match 'changed|unchanged|exited') { break }
}
$m.Write("grep ^root /etc/shadow$cr"); Start-Sleep -Milliseconds 400
Write-Output ('SHADOW: ' + ((ReadS 400) -replace $cr,''))
$m.Close()
