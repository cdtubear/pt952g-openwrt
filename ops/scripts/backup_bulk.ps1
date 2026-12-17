param(
    [string]$Port = 'COM16',
    [string]$PcIP = '192.168.5.2',
    [string]$Mtds = 'mtd3,mtd4,mtd5,mtd6,mtd7',
    [string]$LogFile = 'D:\project\laipu\pt952g-openwrt\ops\logs\backup.log'
)
# Accept comma-separated string (powershell.exe -File cannot pass string arrays reliably)
$MtdList = $Mtds -split ',' | Where-Object { $_.Trim().Length -gt 0 }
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

foreach ($mt in $MtdList) {
    L "=== $mt ==="
    # device md5
    $m.Write("md5sum /dev/$mt`r"); Start-Sleep -Milliseconds 150
    $mo = ReadFor 2500
    $mm = [regex]::Match(($mo -replace "`r",''), '([0-9a-f]{32})\s+/dev/'+[regex]::Escape($mt))
    if ($mm.Success) { L "  dev md5=$($mm.Groups[1].Value)" }
    # cat + tftp
    $m.Write("cat /dev/$mt > /tmp/$mt.bin`r"); Start-Sleep -Seconds 3
    $cmds = "connect $PcIP`nbinary`nput /tmp/$mt.bin $mt.bin`nquit"
    $m.Write("printf '$cmds' | tftp`r"); Start-Sleep -Seconds 12
    $m.Write("rm -f /tmp/$mt.bin`r"); Start-Sleep -Milliseconds 500
}
$m.Close()
L "=== ALL FIRED ==="
