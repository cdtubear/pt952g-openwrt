param([string]$Port='COM16',[string]$User='CUAdmin',[string]$Pass='CUAdmin')
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 100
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
$state = ''
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$buf = New-Object System.Text.StringBuilder
$m.Write("`r")
while ($sw.Elapsed.TotalSeconds -lt 20) {
    if ($m.BytesToRead -gt 0) {
        $b = New-Object byte[] $m.BytesToRead
        $r = $m.Read($b,0,$b.Length)
        [void]$buf.Append([System.Text.Encoding]::ASCII.GetString($b,0,$r))
        $t = $buf.ToString()
        if ($t -match 'login:\s*$') { $m.Write("$User`r"); [void]$buf.Clear(); "sent user" }
        elseif ($t -match 'Password:\s*$') { $m.Write("$Pass`r"); [void]$buf.Clear(); "sent pass" }
        elseif ($t -match '#\s*$') { $state = 'SHELL'; break }
        if ($buf.Length -gt 4000) { [void]$buf.Remove(0,2000) }
    }
    Start-Sleep -Milliseconds 50
}
if ($state -eq 'SHELL') {
    $m.Write("echo SHELL_OK_$(Get-Random)`r")
    Start-Sleep -Milliseconds 300
    $o = ReadFor 800
    "RESULT: " + (($o -replace "`r",'').Trim())
} else {
    "RESULT: NOT_LOGGED_IN tail=" + (($buf.ToString() -replace "`r",'').Trim())
}
$m.Close()
