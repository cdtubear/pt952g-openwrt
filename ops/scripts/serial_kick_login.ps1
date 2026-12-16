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
# Try Ctrl-D to exit any login prompt, then newline
$m.Write([char]4); Start-Sleep -Milliseconds 300
$m.Write("`r"); Start-Sleep -Milliseconds 400
$s = ReadFor 1500
"A: [" + ($s -replace "`r",'\r' -replace "`n",'\n') + "]"
# Then newline again
$m.Write("`n")
$s2 = ReadFor 1500
"B: [" + ($s2 -replace "`r",'\r' -replace "`n",'\n') + "]"
$m.Close()
