param([string]$Port='COM16')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 150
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
function SendL($cmd,$wait){ $m.Write("$cmd`r"); Start-Sleep -Milliseconds 150; return (ReadFor $wait) }

[void](SendL '' 300)
$m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 400; [void](ReadFor 500)
$m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 500; [void](ReadFor 800)

"=== PING PC ==="
(SendL 'ping -c 2 192.168.1.2' 3000) -replace "`r",""
"=== NC HELP ==="
(SendL 'nc 2>&1 | head -20' 1500) -replace "`r",""
$m.Close()
