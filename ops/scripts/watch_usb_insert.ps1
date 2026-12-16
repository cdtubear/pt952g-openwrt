param([string]$Port = 'COM16', [int]$Sec = 60, [string]$OutFile = 'D:\project\laipu\pt952g-openwrt\ops\logs\usb_insert.log')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 200
$m.DtrEnable = $false
$m.RtsEnable = $false
try { $m.Open() } catch { Write-Output "PORT_BUSY"; exit 1 }
# wake console
$m.Write("`r"); Start-Sleep -Milliseconds 300
$sb = New-Object System.Text.StringBuilder
$end = (Get-Date).AddSeconds($Sec)
while ((Get-Date) -lt $end) {
  try {
    $n = $m.BytesToRead
    if ($n -gt 0) { $b = New-Object byte[] $n; $r = $m.Read($b,0,$n); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) }
  } catch {}
  Start-Sleep -Milliseconds 40
}
$m.Close()
[System.IO.File]::WriteAllText($OutFile, $sb.ToString())
Write-Output "captured $($sb.Length) chars"
