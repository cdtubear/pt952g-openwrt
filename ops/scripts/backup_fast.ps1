param(
    [string]$Port = 'COM16',
    [string]$PcIP = '192.168.5.2',
    [string[]]$Mtds = @('mtd2','mtd3','mtd4','mtd5','mtd6','mtd7'),
    [string]$BackupDir = 'D:\project\laipu\pt952g-openwrt\ops\backup\stock-20261216',
    [string]$LogFile = 'D:\project\laipu\pt952g-openwrt\ops\logs\backup.log'
)
$ErrorActionPreference = 'Continue'
function L($msg) { $line = "[$(Get-Date -Format 'HH:mm:ss')] $msg"; Write-Output $line; Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 }
New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null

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
function SendRaw($cmd){ $m.Write("$cmd`r") }

# Clean shell
for ($i=0; $i -lt 6; $i++) { $m.Write([char]3); Start-Sleep -Milliseconds 60 }
$m.Write("`r"); Start-Sleep -Milliseconds 300; [void](ReadFor 400)
[void](SendRaw 'quit'); Start-Sleep -Milliseconds 200; [void](ReadFor 300)

$devMd5 = @{}
foreach ($mt in $Mtds) {
    L "=== $mt ==="
    # device md5
    $m.Write("md5sum /dev/$mt`r"); Start-Sleep -Milliseconds 150
    $mo = ReadFor 2500
    $mm = [regex]::Match(($mo -replace "`r",''), '([0-9a-f]{32})\s+/dev/'+[regex]::Escape($mt))
    if ($mm.Success) { $devMd5[$mt] = $mm.Groups[1].Value; L "  dev md5=$($mm.Groups[1].Value)" }

    # cat then tftp - do not wait for markers, just fire and fixed-wait
    SendRaw "cat /dev/$mt > /tmp/$mt.bin"
    Start-Sleep -Seconds 3
    $cmds = "connect $PcIP`nbinary`nput /tmp/$mt.bin $mt.bin`nquit"
    SendRaw "printf '$cmds' | tftp"
    Start-Sleep -Seconds 12
    SendRaw "rm -f /tmp/$mt.bin"
    Start-Sleep -Milliseconds 500

    # check PC file
    $f = Join-Path $BackupDir "$mt.bin"
    if (Test-Path -LiteralPath $f) {
        $sz = (Get-Item -LiteralPath $f).Length
        $pc = (Get-FileHash -LiteralPath $f -Algorithm MD5).Hash.ToLower()
        L "  PC file: $sz bytes md5=$pc"
    } else { L "  PC file MISSING" }
}
$m.Close()
L "=== VERIFY DONE ==="
