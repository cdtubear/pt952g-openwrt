param(
    [string]$Port = 'COM16',
    [string]$PcIP = '192.168.5.2',
    [string]$Specs = 'mtd4:60,mtd5:150,mtd6:60,mtd7:150',
    [string]$LogFile = 'D:\project\laipu\pt952g-openwrt\ops\logs\backup.log'
)
function L($msg) { $line = "[$(Get-Date -Format 'HH:mm:ss')] $msg"; Write-Output $line; Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 }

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

# clean shell
for ($i=0; $i -lt 6; $i++) { $m.Write([char]3); Start-Sleep -Milliseconds 60 }
$m.Write("`r"); Start-Sleep -Milliseconds 300; [void](ReadFor 400)
$m.Write("quit`r"); Start-Sleep -Milliseconds 200; [void](ReadFor 300)

foreach ($spec in ($Specs -split ',')) {
    $parts = $spec.Split(':')
    $mt = $parts[0]
    $wait = [int]$parts[1]
    L "=== $mt (wait ${wait}s) ==="
    # cat to tmp (large partitions take time too)
    $m.Write("cat /dev/$mt > /tmp/$mt.bin`r"); Start-Sleep -Seconds 10
    $cmds = "connect $PcIP`nbinary`nput /tmp/$mt.bin $mt.bin`nquit"
    $m.Write("printf '$cmds' | tftp`r")
    Start-Sleep -Seconds $wait
    $m.Write("rm -f /tmp/$mt.bin`r"); Start-Sleep -Milliseconds 500
}
$m.Close()
L "=== LARGE DONE ==="
