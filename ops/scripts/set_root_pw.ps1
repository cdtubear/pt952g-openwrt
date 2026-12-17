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
    Start-Sleep -Milliseconds 30
  }
  return $sb.ToString()
}
[void](ReadS 300)
$m.Write("`r"); Start-Sleep -Milliseconds 400; [void](ReadS 400)
# openssl passwd -5 -salt pt952gx password => $5$pt952gx$CPMe.ba7rSuSKf5y9jyfCot185/3eT.IkOajldIuoEA
# SHA-256 crypt (same type busybox passwd uses); write full shadow line.
# single-quoted PS string keeps $ literal; sed delimiter |
$cmd = 'sed -i ''s|^root:.*|root:$5$pt952gx$CPMe.ba7rSuSKf5y9jyfCot185/3eT.IkOajldIuoEA:0:0:99999:7:::|'' /etc/shadow' + "`r"
$m.Write($cmd); Start-Sleep -Milliseconds 600
$o  = ReadS 600
Write-Output ($o -replace "`r","")
$m.Write("grep ^root: /etc/shadow`r"); Start-Sleep -Milliseconds 500
$o2  = ReadS 500
Write-Output ($o2 -replace "`r","")
$m.Close()
