param(
    [Parameter(Mandatory=$true)][string]$Sysupgrade,
    [string]$Port = 'COM16',
    [string]$PcIP = '192.168.1.2',
    [int]$HttpPort = 8000,
    [switch]$SkipEnv,
    [switch]$Reboot
)
# ============================================================================
# PT952G 首次刷机：原厂固件（3.18）→ OpenWrt，只写银行 B
#
# 原则（见 docs/PROGRESS-变更文档同步记录.md「刷机原则」）：
#   - 只写银行 B：k1=/dev/mtd6，rootfs=/dev/mtd7；绝对不碰银行 A(k0/r0/原厂)
#   - 设备当前是原厂系统在线（串口登录 CUAdmin/CUAdmin）
#   - 传输走 HTTP（wget，快），不依赖串口带宽
#   - 写完后设置 U-Boot 槽位 sw_commit=1 + sw_tryactive=2 → 断电/reboot 进 OpenWrt
#   - 后续升级（OpenWrt 已跑起来，reboot 已修好）走 SSH+sysupgrade（快路径）：
#       ops/scripts/sysupgrade_ssh.py
# ============================================================================
$ErrorActionPreference = 'Stop'

function Say($m) { Write-Output ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) }

if (-not (Test-Path -LiteralPath $Sysupgrade)) { throw "sysupgrade file not found: $Sysupgrade" }

# ---- 1. 拆分 sysupgrade.bin → kernel.bin / root.bin ---------------------
$work = Join-Path $env:TEMP 'pt952g-flash'
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Path $work -Force | Out-Null

$splitPy = Join-Path $PSScriptRoot 'split_sysupgrade.py'
Say "split $Sysupgrade -> $work"
& python $splitPy $Sysupgrade $work | ForEach-Object { Say "  $_" }
if ($LASTEXITCODE -ne 0) { throw "split_sysupgrade failed" }

function Md5($p) { (Get-FileHash -LiteralPath $p -Algorithm MD5).Hash.ToLower() }
$kMd5 = Md5 (Join-Path $work 'kernel.bin')
$rMd5 = Md5 (Join-Path $work 'root.bin')
Say "kernel.bin md5=$kMd5"
Say "root.bin   md5=$rMd5"

# ---- 2. 起 HTTP 服务（PC 侧 192.168.1.2:8000） -------------------------
$srv = Start-Process -FilePath 'python' -ArgumentList @(
    '-m', 'http.server', "$HttpPort", '--bind', '0.0.0.0', '--directory', $work
) -WindowStyle Hidden -PassThru
Say "http server pid=$($srv.Id) port=$HttpPort dir=$work"
Start-Sleep -Milliseconds 1200
try {
    $probe = Invoke-WebRequest -Uri "http://192.168.1.1:9/" -TimeoutSec 1 -ErrorAction Stop
} catch { }
# 确认服务起来（从本机访问 127.0.0.1）
try {
    $null = Invoke-WebRequest -Uri "http://127.0.0.1:$HttpPort/kernel.bin" -Method Head -TimeoutSec 3
    Say "http server reachable on 127.0.0.1:$HttpPort"
} catch {
    Say "WARN: http server self-check failed: $($_.Exception.Message)"
}

# ---- 3. 串口登录原厂 ------------------------------------------------
$m = New-Object System.IO.Ports.SerialPort $Port, 115200, 'None', 8, 'One'
$m.ReadTimeout = 100
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()
function ReadFor($ms) {
    $sb = New-Object System.Text.StringBuilder
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $ms) {
        try {
            if ($m.BytesToRead -gt 0) {
                $b = New-Object byte[] $m.BytesToRead
                $r = $m.Read($b, 0, $b.Length)
                [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b, 0, $r))
            }
        } catch { }
        Start-Sleep -Milliseconds 25
    }
    return $sb.ToString()
}

# 等登录提示（原厂上电后是 login: / Password:）
$loggedIn = $false
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$buf = New-Object System.Text.StringBuilder
$m.Write("`r")
while ($sw.Elapsed.TotalSeconds -lt 30) {
    if ($m.BytesToRead -gt 0) {
        $b = New-Object byte[] $m.BytesToRead
        $r = $m.Read($b, 0, $b.Length)
        [void]$buf.Append([System.Text.Encoding]::ASCII.GetString($b, 0, $r))
        $t = $buf.ToString()
        if ($t -match 'login:\s*$') {
            $m.Write("CUAdmin`r"); [void]$buf.Clear()
        } elseif ($t -match 'Password:\s*$') {
            $m.Write("CUAdmin`r"); [void]$buf.Clear()
        } elseif ($t -match '#\s*$' -and $t -match '(Smart Home|root|CUAdmin)') {
            $loggedIn = $true; break
        } elseif ($t -match '#\s*$') {
            # prompt without banner (already logged in)
            $loggedIn = $true; break
        }
        if ($buf.Length -gt 4000) { [void]$buf.Remove(0, 2000) }
    }
    Start-Sleep -Milliseconds 50
}
if (-not $loggedIn) {
    Say "login not detected, last text: $(($buf.ToString() -replace "`r",'').Trim())"
    $m.Close(); if ($srv) { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue }
    throw "serial login failed"
}
Say "serial login OK"

function SendCmd($cmd, $timeoutSec = 30) {
    $m.Write("$cmd`r")
    $out = New-Object System.Text.StringBuilder
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
        if ($m.BytesToRead -gt 0) {
            $b = New-Object byte[] $m.BytesToRead
            $r = $m.Read($b, 0, $b.Length)
            [void]$out.Append([System.Text.Encoding]::ASCII.GetString($b, 0, $r))
            $cur = $out.ToString()
            # Prompt appears as "# " or "#\r\n" at end of captured text
            if ($cur -match '#\s*$' -and $cur.Length -gt 0 -and $cur -match "`n") { break }
        }
        Start-Sleep -Milliseconds 30
    }
    return ($out.ToString() -replace "`r", '')
}

$needKernelWrite = $true
$needRootWrite = $true

try {
    # ---- 4. 下载 kernel 并校验 --------------------------------------
    Say "wget kernel.bin"
    $o = SendCmd "cd /tmp && rm -f k1.bin root.bin && wget -O k1.bin http://${PcIP}:${HttpPort}/kernel.bin" 60
    Say ($o.Trim())

    $o = SendCmd "md5sum /tmp/k1.bin" 30
    Say ($o.Trim())
    if ($o -notmatch [regex]::Escape($kMd5)) { throw "kernel md5 mismatch after wget (expect $kMd5)" }

    # ---- 5. 写 k1 (mtd6) --------------------------------------------
    Say "flash_erase /dev/mtd6 0 0"
    $o = SendCmd "flash_erase /dev/mtd6 0 0" 120
    Say ($o.Trim())

    Say "cat kernel > /dev/mtd6"
    $o = SendCmd "cat /tmp/k1.bin > /dev/mtd6" 120
    Say ($o.Trim())

    $o = SendCmd "sync; md5sum /dev/mtd6" 60
    Say ($o.Trim())
    if ($o -notmatch [regex]::Escape($kMd5)) { throw "mtd6 md5 mismatch after write (expect $kMd5)" }
    Say "mtd6 (k1) written & verified OK"

    # ---- 6. 下载 root 并校验 & 写 mtd7 -------------------------------
    Say "wget root.bin"
    $o = SendCmd "wget -O root.bin http://${PcIP}:${HttpPort}/root.bin" 120
    Say ($o.Trim())

    $o = SendCmd "md5sum /tmp/root.bin" 30
    Say ($o.Trim())
    if ($o -notmatch [regex]::Escape($rMd5)) { throw "root md5 mismatch after wget (expect $rMd5)" }

    Say "flash_erase /dev/mtd7 0 0"
    $o = SendCmd "flash_erase /dev/mtd7 0 0" 180
    Say ($o.Trim())

    Say "cat root > /dev/mtd7"
    $o = SendCmd "cat /tmp/root.bin > /dev/mtd7" 180
    Say ($o.Trim())

    $o = SendCmd "sync; md5sum /dev/mtd7" 90
    Say ($o.Trim())
    if ($o -notmatch [regex]::Escape($rMd5)) { throw "mtd7 md5 mismatch after write (expect $rMd5)" }
    Say "mtd7 (rootfs) written & verified OK"

    # ---- 7. U-Boot 槽位 ---------------------------------------------------
    if (-not $SkipEnv) {
        Say "set U-Boot env: sw_commit=1 sw_tryactive=2"
        $o = SendCmd "nv setenv sw_commit 1; nv setenv sw_tryactive 2; echo ENV_DONE" 30
        Say ($o.Trim())
        $o = SendCmd "nv getenv sw_commit; nv getenv sw_tryactive" 30
        Say ($o.Trim())
        if ($o -notmatch 'sw_commit\s*1|1\s*$') { Say "WARN: env verify uncertain, check manually via U-Boot if boot fails" }
    } else { Say "-SkipEnv given, env untouched" }

    Say "flash complete. Bank A (k0/r0) untouched."
    if ($Reboot) {
        Say "sending reboot..."
        $m.Write("reboot`r")
        Start-Sleep -Seconds 3
    } else {
        Say "NOW: power-cycle the device (断电重启) to boot OpenWrt from bank B"
        Say "  or run: reboot  (in the stock shell console)"
    }
}
finally {
    if ($m.IsOpen) { $m.Close() }
    if ($srv) { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue }
}
