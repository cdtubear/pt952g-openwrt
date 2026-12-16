param([string]$Port='COM16')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 200
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()
function ReadFor($ms) {
    $sb = New-Object System.Text.StringBuilder
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $ms) {
        try { if ($m.BytesToRead -gt 0) { $b=New-Object byte[] $m.BytesToRead; $r=$m.Read($b,0,$b.Length); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) } } catch {}
        Start-Sleep -Milliseconds 25
    }
    return $sb.ToString()
}
# flush any pending bytes first
$junk = ReadFor 300
"PENDING: [" + ($junk -replace "`r",'\r' -replace "`n",'\n') + "]"
$m.Write("`r")
Start-Sleep -Milliseconds 300
$s = ReadFor 1200
"RAW: [" + ($s -replace "`r",'\r' -replace "`n",'\n') + "]"
$m.Close()
