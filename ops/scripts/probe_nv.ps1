param([string]$Port='COM16')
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
function SendL($cmd,$wait){ $m.Write("$cmd`r"); Start-Sleep -Milliseconds 120; return (ReadFor $wait) }

# Ctrl-C blast then login
for ($i=0; $i -lt 8; $i++) { $m.Write([char]3); Start-Sleep -Milliseconds 70 }
$m.Write("`r"); Start-Sleep -Milliseconds 400; [void](ReadFor 600)
$m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 350; [void](ReadFor 500)
$m.Write("CUAdmin`r"); Start-Sleep -Milliseconds 450; [void](ReadFor 800)

"=== nv usage ==="
(SendL 'nv 2>&1 | head -30; echo ---; nv --help 2>&1 | head -20' 2500) -replace "`r",''
"=== current env ==="
(SendL 'nv getenv sw_commit; nv getenv sw_tryactive; nv getenv sw_active; echo ---; nv show 2>&1 | head -10' 2500) -replace "`r",''
$m.Close()
