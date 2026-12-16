param([string]$Port = 'COM16')
$b64 = Get-Content -Raw 'C:\Users\Danny\AppData\Local\Temp\wwan_net_b64.txt'
$b64 = $b64.Trim()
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
    Start-Sleep -Milliseconds 15
  }
  return $sb.ToString()
}
$cr = [char]13
[void](ReadS 200)
$m.Write("mkdir -p /etc/hotplug.d/net$cr"); Start-Sleep -Milliseconds 300; [void](ReadS 300)
# write base64 in 120-char chunks
$m.Write(": > /tmp/wwan.b64$cr"); Start-Sleep -Milliseconds 200; [void](ReadS 200)
for ($i=0; $i -lt $b64.Length; $i+=120) {
  $chunk = $b64.Substring($i, [Math]::Min(120, $b64.Length-$i))
  $m.Write("echo -n '$chunk' >> /tmp/wwan.b64$cr")
  Start-Sleep -Milliseconds 120
  [void](ReadS 120)
}
$m.Write("base64 -d /tmp/wwan.b64 > /etc/hotplug.d/net/10-wwan-net$cr"); Start-Sleep -Milliseconds 400
$m.Write("chmod +x /etc/hotplug.d/net/10-wwan-net$cr"); Start-Sleep -Milliseconds 300
$m.Write("wc -c /etc/hotplug.d/net/10-wwan-net$cr"); Start-Sleep -Milliseconds 400
Write-Output ('RESULT: ' + ((ReadS 500) -replace $cr,''))
$m.Close()
