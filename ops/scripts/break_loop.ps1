param([string]$Port='COM16')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 100
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()
function ReadFor($ms) {
    $sb = New-Object System.Text.StringBuilder
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $ms) {
        try { if ($m.BytesToRead -gt 0) { $b=New-Object byte[] $m.BytesToRead; $r=$m.Read($b,0,$b.Length); [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r)) } } catch {}
        Start-Sleep -Milliseconds 20
    }
    return $sb.ToString()
}
# Blast Ctrl-C and newlines to break whatever is running
for ($i=0; $i -lt 10; $i++) {
    $m.Write([char]3)
    Start-Sleep -Milliseconds 100
}
$m.Write("`n`r")
Start-Sleep -Milliseconds 500
$o = ReadFor 1500
"=== AFTER BLAST ==="
(($o -replace "`r","").Trim()) -split "`n" | Select-Object -Last 10
# Now try login sequence
$m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 400; [void](ReadFor 500)
$m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 500; $o2 = ReadFor 1000
"=== LOGIN TRY ==="
(($o2 -replace "`r","").Trim()) -split "`n" | Select-Object -Last 8
$m.Close()
