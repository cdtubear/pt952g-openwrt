param(
    [string]$Port = 'COM16',
    [int]$TimeoutSec = 150,
    [switch]$BootStock
)
# Catch the U-Boot prompt on power-up and switch boot back to bank A (stock):
#   setenv sw_commit 0 ; saveenv ; reset
# (bank B currently has an unbootable kernel -> panic; bank A stock is intact.)
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 80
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

Write-Output "waiting for power cycle + U-Boot (send key when boot text appears)..."

$gotPrompt = $false
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$acc = ''
while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec -and -not $gotPrompt) {
    if ($m.BytesToRead -gt 0) {
        $b = New-Object byte[] $m.BytesToRead
        $r = $m.Read($b,0,$b.Length)
        $s = [System.Text.Encoding]::ASCII.GetString($b,0,$r)
        $acc += $s
        if ($acc.Length -gt 4000) { $acc = $acc.Substring($acc.Length-2000) }
        # hit any key / U-Boot text appears -> spam keys to interrupt autoboot
        if ($s -match 'Hit any key|U-Boot|autoboot|bootcmd') {
            for ($i=0; $i -lt 40; $i++) { $m.Write("`r"); Start-Sleep -Milliseconds 40 }
        }
        if ($s -match '9607C/9603C#|#\s*$') { $gotPrompt = $true }
    }
    Start-Sleep -Milliseconds 20
}
if (-not $gotPrompt) {
    "TIMEOUT: U-Boot prompt not caught. tail=[" + ($acc -replace "`r",'').Substring([Math]::Max(0,$acc.Length-300)) + "]"
    $m.Close(); exit 1
}
"U-BOOT PROMPT CAUGHT"
# verify we are at prompt
$m.Write("printenv sw_commit`r"); Start-Sleep -Milliseconds 300
$o = ReadFor 1200
($o -replace "`r",'')
if ($BootStock) {
    $m.Write("setenv sw_commit 0`r"); Start-Sleep -Milliseconds 200; [void](ReadFor 500)
    $m.Write("saveenv`r"); Start-Sleep -Milliseconds 300; $o2 = ReadFor 1500
    "saveenv: " + (($o2 -replace "`r",'').Trim())
    $m.Write("reset`r")
    "reset sent; capturing boot for 40s..."
    $o3 = ReadFor 40000
    [System.IO.File]::WriteAllText('D:\project\laipu\pt952g-openwrt\ops\logs\boot_stock_again.log', $o3)
    $lines = ($o3 -replace "`r",'') -split "`n"
    ($lines | Where-Object { $_ -match 'Linux version|Smart Home|login:|U-Boot|panic' } | Select-Object -First 10)
}
$m.Close()
