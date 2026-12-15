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

# Clear any stuck process
$m.Write([char]3); Start-Sleep -Milliseconds 300; [void](ReadFor 400)
$m.Write("`r"); Start-Sleep -Milliseconds 400; $s = ReadFor 800
"=== STATE ==="
($s -replace "`r", "").Trim()

# If we see login/password, log in
if ($s -match 'login:|Password:') {
    $m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 400; [void](ReadFor 500)
    $m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 500; $s2 = ReadFor 800
    "=== AFTER LOGIN ==="
    ($s2 -replace "`r", "").Trim()
}

# Probe
$m.Write("echo ALIVE_$RANDOM; pwd`r"); Start-Sleep -Milliseconds 200; $s3 = ReadFor 1200
"=== PROBE ==="
($s3 -replace "`r", "").Trim()
$m.Close()
