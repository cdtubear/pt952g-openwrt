param([string]$Port='COM16',[string]$User='CUAdmin',[string]$Pass='CUAdmin',[int]$TimeoutSec=30)
$m = New-Object System.IO.Ports.SerialPort $Port,115200,'None',8,'One'
$m.ReadTimeout = 100
$m.DtrEnable = $false; $m.RtsEnable = $false
$m.Open()

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$buf = New-Object System.Text.StringBuilder
$sentUser = $false
$sentPass = $false
$loggedIn = $false
$lastAction = ''

# Kick with a newline
$m.Write("`r")
Start-Sleep -Milliseconds 300

while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
    if ($m.BytesToRead -gt 0) {
        $b = New-Object byte[] $m.BytesToRead
        $r = $m.Read($b,0,$b.Length)
        $chunk = [System.Text.Encoding]::ASCII.GetString($b,0,$r)
        [void]$buf.Append($chunk)
        $txt = $buf.ToString()
        $low = $txt.ToLower()

        # Detect shell prompt
        if ($low -match '(#|\$)\s*$' -and $txt -match '(CUAdmin|Smart Home|root@|~)#') {
            $loggedIn = $true
            "LOGGED_IN"
            break
        }
        # Detect login: prompt (need username)
        if (($txt -match 'login:\s*$') -and -not $sentUser) {
            $m.Write("$User`r")
            $sentUser = $true
            $lastAction = 'sent user'
            "-> sent username"
            [void]$buf.Clear()
        }
        # Detect Password: prompt (need password)
        elseif (($txt -match 'Password:\s*$') -and $sentUser -and -not $sentPass) {
            $m.Write("$Pass`r")
            $sentPass = $true
            $lastAction = 'sent pass'
            "-> sent password"
            [void]$buf.Clear()
        }
        # If prompt reappears after password, login failed - retry with fresh sequence
        elseif (($txt -match 'login:\s*$') -and $sentPass) {
            "login failed, retrying"
            $sentUser = $false; $sentPass = $false
            [void]$buf.Clear()
        }
        if ($buf.Length -gt 4000) { [void]$buf.Remove(0,2000) }
    }
    Start-Sleep -Milliseconds 50
}

"loggedIn=$loggedIn sentUser=$sentUser sentPass=$sentPass last=$lastAction"
"=== TAIL ==="
(($buf.ToString() -replace "`r","").Trim()) -split "`n" | Select-Object -Last 6
$m.Close()
