param([string]$Port='COM16',[string]$User='CUAdmin',[string]$Pass='CUAdmin')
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

# Fresh prompt
$m.Write([char]3); Start-Sleep -Milliseconds 200; [void](ReadFor 300)
$m.Write("`r"); Start-Sleep -Milliseconds 300
$s0 = ReadFor 700
"STEP0: $(($s0 -replace "`r",'').Trim())"

# Send username if login prompt
$m.Write("$User`r"); Start-Sleep -Milliseconds 400
$s1 = ReadFor 700
"STEP1: $(($s1 -replace "`r",'').Trim())"

# Send password
$m.Write("$Pass`r"); Start-Sleep -Milliseconds 500
$s2 = ReadFor 900
"STEP2: $(($s2 -replace "`r",'').Trim())"

# Verify with a command
$m.Write("echo SHELL_READY_123`r"); Start-Sleep -Milliseconds 200
$s3 = ReadFor 1000
"STEP3: $(($s3 -replace "`r",'').Trim())"
$m.Close()
