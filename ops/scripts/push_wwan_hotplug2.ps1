param([string]$Port = 'COM16')
$lines = Get-Content 'D:\project\laipu\pt952g-openwrt\files\etc\hotplug.d\net\10-wwan-net'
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
    Start-Sleep -Milliseconds 10
  }
  return $sb.ToString()
}
$cr = [char]13
[void](ReadS 200)
$m.Write("mkdir -p /etc/hotplug.d/net$cr"); Start-Sleep -Milliseconds 250; [void](ReadS 250)
$m.Write(": > /etc/hotplug.d/net/10-wwan-net$cr"); Start-Sleep -Milliseconds 200; [void](ReadS 200)
foreach ($line in $lines) {
  # Escape for PowerShell double-quoted string: $ -> `$, backslash -> \\, " -> \"
  # so the shell on the device receives the literal $DEVNAME / $ACTION.
  $esc = $line -replace '\$', '`$' -replace '\\', '\\\\' -replace '"', '`"'
  $m.Write("echo `"$esc`" >> /etc/hotplug.d/net/10-wwan-net$cr")
  Start-Sleep -Milliseconds 90
  [void](ReadS 90)
}
$m.Write("chmod +x /etc/hotplug.d/net/10-wwan-net$cr"); Start-Sleep -Milliseconds 300
$m.Write("wc -c /etc/hotplug.d/net/10-wwan-net$cr"); Start-Sleep -Milliseconds 400
Write-Output ('RESULT: ' + ((ReadS 500) -replace $cr,''))
$m.Close()
