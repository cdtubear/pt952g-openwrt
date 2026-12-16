param([string]$Port='COM16',[int]$Sec=3)
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 100
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()
$m.Write("`r")
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$sb = New-Object System.Text.StringBuilder
while ($sw.ElapsedMilliseconds -lt ($Sec*1000)) {
    try { if ($m.BytesToRead -gt 0) { $b=New-Object byte[] $m.BytesToRead; $r=$m.Read($b,0,$b.Length); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) } } catch {}
    Start-Sleep -Milliseconds 40
}
$m.Close()
"=== serial state ==="
(($sb.ToString() -replace "`r",'').Trim()) -split "`n" | Select-Object -Last 12
