param(
    [string]$ListenIP = '192.168.1.2',
    [int]$Port = 9000,
    [string]$OutFile = 'C:\Users\Danny\AppData\Local\Temp\mtd_recv.bin',
    [int]$ExpectBytes = 0
)
# TCP listener that receives one connection and writes bytes to file.
$ErrorActionPreference = 'Stop'
$listener = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Parse($ListenIP)), $Port
$listener.Start()
"LISTENING $ListenIP`:$Port -> $OutFile"
$client = $listener.AcceptTcpClient()
$stream = $client.GetStream()
$fs = [System.IO.File]::Create($OutFile)
$buf = New-Object byte[] 65536
$total = 0
$sw = [System.Diagnostics.Stopwatch]::StartNew()
while ($true) {
    $n = $stream.Read($buf, 0, $buf.Length)
    if ($n -le 0) { break }
    $fs.Write($buf, 0, $n)
    $total += $n
}
$fs.Flush(); $fs.Close()
$elapsed = $sw.Elapsed.TotalSeconds
$client.Close(); $listener.Stop()
"DONE bytes=$total sec=$([math]::Round($elapsed,1)) file=$OutFile"
if ($ExpectBytes -gt 0 -and $total -ne $ExpectBytes) { "WARN expected=$ExpectBytes got=$total" }
