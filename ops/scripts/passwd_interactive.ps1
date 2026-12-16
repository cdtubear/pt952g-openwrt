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
$m.Write("passwd root$cr"); Start-Sleep -Milliseconds 500
$o1 = ReadS 500
Write-Output ('PROMPT1: ' + ($o1 -replace $cr,''))
$m.Write("PT952g@2026$cr"); Start-Sleep -Milliseconds 500
$o2 = ReadS 500
Write-Output ('PROMPT2: ' + ($o2 -replace $cr,''))
$m.Write("PT952g@2026$cr"); Start-Sleep -Milliseconds 800
$o3 = ReadS 800
Write-Output ('RESULT: ' + ($o3 -replace $cr,''))
$m.Write("grep ^root: /etc/shadow | cut -c1-40$cr"); Start-Sleep -Milliseconds 400
$o4 = ReadS 400
Write-Output ('SHADOW: ' + ($o4 -replace $cr,''))
$m.Close()
