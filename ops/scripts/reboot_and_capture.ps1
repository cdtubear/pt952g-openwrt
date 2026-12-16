param([string]$Port='COM16',[int]$Sec=90,[string]$OutFile='D:\project\laipu\pt952g-openwrt\ops\logs\boot_openwrt1.log')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 100
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()
$m.Write("reboot`r")
$sb = New-Object System.Text.StringBuilder
$sw = [System.Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Sec) {
    try {
        if ($m.BytesToRead -gt 0) {
            $b = New-Object byte[] $m.BytesToRead
            $r = $m.Read($b,0,$b.Length)
            [void]$sb.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r))
        }
    } catch {}
    Start-Sleep -Milliseconds 30
}
$m.Close()
$text = $sb.ToString()
[System.IO.File]::WriteAllText($OutFile, $text)
"captured $($text.Length) chars -> $OutFile"
# print key markers
$lines = ($text -replace "`r",'') -split "`n"
$hits = $lines | Where-Object { $_ -match 'Linux version|OpenWrt|procd|BusyBox|U-Boot|bootm|Kernel panic|Unable to mount|init' } | Select-Object -First 25
$hits
