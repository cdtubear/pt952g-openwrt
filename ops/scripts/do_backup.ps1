param(
    [string]$Port = 'COM16',
    [string]$PcIP = '192.168.1.2',
    [string[]]$Mtds = @('mtd1','mtd2','mtd3','mtd4','mtd5','mtd6','mtd7','mtd8','mtd9'),
    [string]$BackupDir = 'D:\project\laipu\pt952g-openwrt\ops\backup\stock-20261216',
    [string]$LogFile = 'D:\project\laipu\pt952g-openwrt\ops\logs\backup.log'
)
$ErrorActionPreference = 'Stop'
function L($msg) { $line = "[$(Get-Date -Format 'HH:mm:ss')] $msg"; Write-Output $line; Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 }
Set-Content -LiteralPath $LogFile -Value '' -Encoding UTF8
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
function SendL($cmd,$wait){ $m.Write("$cmd`r"); Start-Sleep -Milliseconds 100; return (ReadFor $wait) }

# Break any stuck tftp loop / get clean shell
for ($i=0; $i -lt 6; $i++) { $m.Write([char]3); Start-Sleep -Milliseconds 70 }
$m.Write("`r"); Start-Sleep -Milliseconds 300; [void](ReadFor 500)

# If at tftp> prompt, quit
$q = SendL 'quit' 400
[void](ReadFor 300)

$devMd5 = @{}

foreach ($mt in $Mtds) {
    L "=== $mt start ==="
    # device-side md5 first
    $mo = SendL "md5sum /dev/$mt" 4000
    $mm = [regex]::Match(($mo -replace "`r",''), '([0-9a-f]{32})\s+/dev/'+[regex]::Escape($mt))
    if ($mm.Success) { $devMd5[$mt] = $mm.Groups[1].Value; L "  device md5=$($mm.Groups[1].Value)" }

    # cat to tmp
    $c = SendL "cat /dev/$mt > /tmp/$mt.bin" 20000
    # interactive tftp via printf pipe
    $cmds = "connect $PcIP`nbinary`nput /tmp/$mt.bin $mt.bin`nquit"
    $cmd = "printf '$cmds' | tftp 2>&1 | grep -E 'Sent|Error|No such'; echo TFTP_${mt}_END"
    $o = SendL $cmd 900000
    $clean = ($o -replace "`r",'')
    if ($clean -match 'Sent') { L "  $mt tftp: $(([regex]::Match($clean,'Sent \d+ bytes in [\d.]+ seconds')).Value)" }
    else { L "  $mt tftp output: $($clean.Trim())" }
    # cleanup temp on device
    [void](SendL "rm -f /tmp/$mt.bin" 500)
    Start-Sleep -Seconds 1
}

$m.Close()

# Verify PC-side md5 against device-side
L "=== VERIFY ==="
foreach ($mt in $Mtds) {
    $f = Join-Path $BackupDir "$mt.bin"
    if (Test-Path -LiteralPath $f) {
        $pc = (Get-FileHash -LiteralPath $f -Algorithm MD5).Hash.ToLower()
        $dev = $devMd5[$mt]
        if ($dev -and $pc -eq $dev) { L "$mt OK md5=$pc" }
        else { L "$mt MISMATCH pc=$pc dev=$dev" }
    } else { L "$mt MISSING on PC" }
}
L "ALL DONE"
