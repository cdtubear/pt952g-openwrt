param([string]$Port='COM16',[string]$Mtd='mtd1',[string]$PcIP='192.168.1.2')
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
function SendL($cmd,$wait){ $m.Write("$cmd`r"); Start-Sleep -Milliseconds 100; return (ReadFor $wait) }

# Ensure clean shell
for($i=0;$i -lt 3;$i++){ $m.Write([char]3); Start-Sleep -Milliseconds 80 }
$m.Write("`r"); Start-Sleep -Milliseconds 300; [void](ReadFor 500)

# cat mtd to file
"=== cat $Mtd ==="
$o1 = SendL "cat /dev/$Mtd > /tmp/$Mtd.bin && ls -la /tmp/$Mtd.bin" 3000
(($o1 -replace "`r","").Trim())

# tftp interactive via printf pipe
"=== tftp put ==="
$cmds = "connect $PcIP`nbinary`nput /tmp/$Mtd.bin $Mtd.bin`nquit"
$cmd = "printf '$cmds' | tftp 2>&1; echo TFTP_DONE_$Mtd"
$o2 = SendL $cmd 30000
(($o2 -replace "`r","").Trim())

$m.Close()
