param(
    [Parameter(Mandatory)]
    [ValidateSet('Prepare', 'Install', 'Remove')]
    [string] $Action
)

$ErrorActionPreference = 'Stop'
$name = 'WhatsSIPPersonal'
$existing = Get-Service -Name $name -ErrorAction SilentlyContinue

if ($Action -in @('Prepare', 'Remove')) {
    if ($existing -and $existing.Status -ne 'Stopped') {
        Stop-Service -Name $name
        $existing.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
    }
    if ($Action -eq 'Remove' -and $existing) {
        & sc.exe delete $name
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove the WhatsSIP service.' }
    }
    exit
}

$parent = Join-Path $env:ProgramData 'Waller.UK'
$data = Join-Path $parent 'WhatsSIP Personal'
foreach ($path in @($parent, $data)) {
    $directory = New-Item -ItemType Directory -Force -Path $path
    if (($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'The service data directory cannot be a junction or symbolic link.'
    }
    & icacls.exe $path /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-19:(OI)(CI)M' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Could not protect the service data directory.' }
}
foreach ($namePart in @('secrets', 'config', 'state', 'tls')) {
    $directory = New-Item -ItemType Directory -Force -Path (Join-Path $data $namePart)
    if (($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'A service data folder is a junction or symbolic link.'
    }
}

if (-not (Test-Path -LiteralPath (Join-Path $data 'state\session.db'))) {
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        foreach ($secret in @('session-key', 'admin-password', 'sip-password')) {
            $file = Join-Path $data "secrets\$secret"
            if (-not (Test-Path -LiteralPath $file)) {
                $bytes = New-Object byte[] 32
                $rng.GetBytes($bytes)
                $text = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
                $stream = [IO.File]::Open($file, [IO.FileMode]::CreateNew)
                try {
                    $value = [Text.Encoding]::ASCII.GetBytes($text)
                    $stream.Write($value, 0, $value.Length)
                } finally {
                    $stream.Dispose()
                }
            }
        }
    } finally {
        $rng.Dispose()
    }
}

$exe = Join-Path $PSScriptRoot 'whatssip.exe'
$command = '\"{0}\" --service' -f $exe
$verb = if ($existing) { 'config' } else { 'create' }
& sc.exe $verb $name binPath= $command start= auto obj= 'NT AUTHORITY\LocalService' DisplayName= 'WhatsSIP Personal'
if ($LASTEXITCODE -ne 0) { throw 'Could not register the WhatsSIP service.' }
Start-Service -Name $name
$deadline = [DateTime]::UtcNow.AddSeconds(20)
do {
    try {
        $page = Invoke-WebRequest -Uri 'http://127.0.0.1:8443/login' -UseBasicParsing -TimeoutSec 2
        if ($page.StatusCode -eq 200 -and $page.Content -match 'WhatsSIP') { exit 0 }
    } catch {}
    Start-Sleep -Seconds 1
} while ([DateTime]::UtcNow -lt $deadline)

throw 'The service did not open the dashboard. See whatssip.log in the ProgramData folder.'
