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
    Start-Sleep -Milliseconds 20
  }
  return $sb.ToString()
}
$cr = [char]13
[void](ReadS 200)
$m.Write("root$cr"); Start-Sleep -Milliseconds 400
Write-Output ('USER: ' + ((ReadS 400) -replace $cr,''))
$m.Write("$cr"); Start-Sleep -Milliseconds 700
$o = ReadS 700
Write-Output ('PASS: ' + ($o -replace $cr,''))
$m.Write("echo SHELL_READY$cr"); Start-Sleep -Milliseconds 500
Write-Output ('CHECK: ' + ((ReadS 500) -replace $cr,''))
$m.Close()
