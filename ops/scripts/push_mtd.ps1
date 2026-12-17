param([string]$Port='COM16',[string]$Mtd='mtd1')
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

"=== PUSH $Mtd ==="
# Use nc to push mtd partition to PC listener; run in background on device so shell returns
$cmd = "cat /dev/$Mtd | nc 192.168.5.2 9000"
$out = SendL $cmd 8000
($out -replace "`r", "").Trim()
$m.Close()
