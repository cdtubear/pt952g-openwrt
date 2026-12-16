param(
    [string]$Port = 'COM16',
    [Parameter(Mandatory=$true)][string]$Cmd,
    [int]$WaitMs = 2500
)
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
[void](ReadFor 300)
$m.Write("$Cmd`r")
Start-Sleep -Milliseconds 150
$out = ReadFor $WaitMs
$m.Close()
Write-Output ($out -replace "`r","")
