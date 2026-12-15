param([string]$Port='COM16',[int]$Sec=20,[string]$OutFile='')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 200
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()
$sb = New-Object System.Text.StringBuilder
$sw = [System.Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Sec) {
    try { if ($m.BytesToRead -gt 0) { $b=New-Object byte[] $m.BytesToRead; $r=$m.Read($b,0,$b.Length); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) } } catch {}
    Start-Sleep -Milliseconds 50
}
$m.Close()
$text = $sb.ToString()
if ($OutFile) { [System.IO.File]::WriteAllText($OutFile, $text) }
"bytes=$($text.Length)"
($text -replace "`r", "").Trim() | Select-Object -Last 1
# print last meaningful lines
$lines = ($text -split "`n") | Where-Object { $_.Trim().Length -gt 0 }
$lines | Select-Object -Last 8
