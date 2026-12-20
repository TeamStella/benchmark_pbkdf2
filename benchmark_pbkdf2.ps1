param(
    [string]$Password = 'test1234',
    [string]$Salt = '0123456789abcdef0123456789abcdef',
    [int]$Iterations = 600000,
    [int]$Count = 5
)

$saltBytes = [System.Text.Encoding]::ASCII.GetBytes($Salt)
$pwBytes = [System.Text.Encoding]::UTF8.GetBytes($Password)

$sw = [System.Diagnostics.Stopwatch]::StartNew()
for ($i = 0; $i -lt $Count; $i++) {
    $kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes(
        $pwBytes,
        $saltBytes,
        $Iterations,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256
    )
    [void]$kdf.GetBytes(32)
    $kdf.Dispose()
}
$sw.Stop()

$msPer = $sw.Elapsed.TotalMilliseconds / $Count
$hps = 1000.0 / $msPer

Write-Output "=== CPU Benchmark (PBKDF2-HMAC-SHA256) ==="
Write-Output ("Iterations: {0}" -f $Iterations)
Write-Output ("CPU 1-thread: {0:F1} ms/hash ({1:F2} H/s), total {2:F2} s for {3} hashes" -f $msPer, $hps, $sw.Elapsed.TotalSeconds, $Count)
Write-Output ("Logical CPUs: {0}" -f [Environment]::ProcessorCount)

Write-Output ""
Write-Output "=== GPU Benchmark (Hashcat -m 10900) ==="
$hashcatDir = Get-ChildItem -Directory $PSScriptRoot -Filter 'hashcat-*' -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $hashcatDir) {
    Write-Output "hashcat-* folder not found in $PSScriptRoot"
    exit 0
}

$hashcatExe = Join-Path $hashcatDir.FullName 'hashcat.exe'
if (-not (Test-Path $hashcatExe)) {
    Write-Output "hashcat.exe not found at $hashcatExe"
    exit 0
}

Push-Location $hashcatDir.FullName
try {
    $output = & $hashcatExe -b -m 10900 --backend-ignore-cuda --quiet 2>&1 | ForEach-Object { "$_" } | Out-String
}
finally {
    Pop-Location
}

$speedLine = ($output -split "`r?`n") | Where-Object { $_ -match 'Speed\.#\d+' } | Select-Object -First 1
$loopsMatch = [regex]::Match($output, '\[Iterations:\s*(\d+)\]')
if ($speedLine) {
    Write-Output $speedLine.Trim()
    $m = [regex]::Match($speedLine, ':\s*([\d\.]+)\s*([kMG]?H/s)')
    if ($m.Success -and $loopsMatch.Success) {
        $val = [double]$m.Groups[1].Value
        $unit = $m.Groups[2].Value
        $baseHps = switch ($unit) {
            'kH/s' { $val * 1e3 }
            'MH/s' { $val * 1e6 }
            'GH/s' { $val * 1e9 }
            default { $val }
        }
        $baseIter = [double]$loopsMatch.Groups[1].Value
        $scaledHps = $baseHps * ($baseIter / $Iterations)
        Write-Output ("Scaled to {0} iterations: ~{1:F1} H/s ({2:F1}x vs CPU 1-thread)" -f $Iterations, $scaledHps, ($scaledHps / $hps))
    }
}
else {
    Write-Output $output
}
