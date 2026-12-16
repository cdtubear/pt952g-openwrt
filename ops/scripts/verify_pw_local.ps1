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
$m.Write("$cr"); Start-Sleep -Milliseconds 300; [void](ReadS 300)
# spawn a fresh login on a new tty via telnet-style: use `login` in a subshell
$m.Write("login$cr"); Start-Sleep -Milliseconds 600
Write-Output ('PROMPT: ' + ((ReadS 600) -replace $cr,''))
$m.Write("root$cr"); Start-Sleep -Milliseconds 400
Write-Output ('USER: ' + ((ReadS 400) -replace $cr,''))
$m.Write("password$cr"); Start-Sleep -Milliseconds 800
$o = ReadS 800
Write-Output ('AUTH: ' + ($o -replace $cr,''))
$m.Close()
