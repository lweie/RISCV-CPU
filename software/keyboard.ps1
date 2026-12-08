param([ValidatePattern('^COM[0-9]+$')][string]$Port)

$ErrorActionPreference = 'Stop'
$ports = [System.IO.Ports.SerialPort]::GetPortNames()
if (!$Port) {
    Write-Host "Available ports: $($ports -join ', ')"
    $Port = Read-Host 'Enter the Basys 3 USB serial port (e.g. COM5)'
}
if ($Port -notin $ports) { throw "Serial port $Port is unavailable." }

$serial = [System.IO.Ports.SerialPort]::new($Port, 115200, 'None', 8, 'One')
$serial.WriteTimeout = 500
try {
    $serial.Open()
    Write-Host "$Port 115200 8N1 | WASD: move | R: center | X: ignored by CPU | Esc: exit"
    while ($true) {
        $key = [Console]::ReadKey($true)
        if ($key.Key -eq [ConsoleKey]::Escape) { break }
        if ($key.KeyChar -match '^[wasdrx]$') {
            $serial.Write([string]$key.KeyChar)
        }
    }
} finally {
    $serial.Dispose()
}
