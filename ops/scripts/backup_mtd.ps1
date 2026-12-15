param(
    [string]$Port = 'COM16',
    [string[]]$Mtds = @('mtd1'),
    [string]$PcIP = '192.168.1.2',
    [int]$PerMtdSec = 120
)
$ErrorActionPreference = 'Stop'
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
function SendL($cmd,$wait){ $m.Write("$cmd`r"); Start-Sleep -Milliseconds 120; return (ReadFor $wait) }

# Ensure we have a login prompt, then log in
[void](SendL '' 300)
$s = ReadFor 600
if ($s -match 'login:|Password:') {
    $m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 350; [void](ReadFor 500)
    $m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 450; [void](ReadFor 700)
}
# Verify shell
$v = SendL 'echo BACKUP_SHELL_OK' 800
if ($v -notmatch 'BACKUP_SHELL_OK') {
    "ERROR: shell not ready -> $($v -replace "`r",'')"
    $m.Close(); exit 1
}
"shell ready"

foreach ($mtd in $Mtds) {
    "=== backing up $mtd ==="
    # cat mtd to a temp file then tftp PUT to PC
    $cmd = "cat /dev/$mtd > /tmp/$mtd.bin && tftp -p -l /tmp/$mtd.bin -r $mtd.bin $PcIP && echo UPLOAD_${mtd}_DONE"
    $out = SendL $cmd ($PerMtdSec * 1000)
    $clean = ($out -replace "`r", "")
    if ($clean -match "UPLOAD_${mtd}_DONE") {
        "  $mtd uploaded OK"
    } else {
        "  $mtd result: $($clean.Trim())"
    }
}
$m.Close()
