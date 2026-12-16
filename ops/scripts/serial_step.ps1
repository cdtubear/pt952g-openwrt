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
$m.Write("`r")
$s = ReadFor 800
if ($s.Length -eq 0) { "SILENT" } else { "GOT: " + (($s -replace "`r",'').Trim()) }
# try Ctrl-C to break any stuck process then read again
$m.Write([char]3); Start-Sleep -Milliseconds 200
$s2 = ReadFor 600
"AFTER_CTRLC: " + (($s2 -replace "`r",'').Trim())
$m.Close()
