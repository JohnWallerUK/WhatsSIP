$ErrorActionPreference = 'Stop'

try {
    $data = Join-Path $env:LOCALAPPDATA 'Waller.UK\WhatsSIP Personal'
    $null = New-Item -ItemType Directory -Force -Path $data

    $userSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls.exe $data /inheritance:r /grant:r "*${userSid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not protect the WhatsSIP data directory.'
    }

    foreach ($directory in @('secrets', 'config', 'state', 'tls')) {
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $data $directory)
    }

    $database = Join-Path $data 'state\session.db'
    if (-not (Test-Path -LiteralPath $database)) {
        $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try {
            foreach ($name in @('session-key', 'admin-password', 'sip-password')) {
                $path = Join-Path $data "secrets\$name"
                if (-not (Test-Path -LiteralPath $path)) {
                    $bytes = New-Object byte[] 32
                    $random.GetBytes($bytes)
                    $password = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
                    $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew)
                    try {
                        $value = [Text.Encoding]::ASCII.GetBytes($password)
                        $stream.Write($value, 0, $value.Length)
                    } finally {
                        $stream.Dispose()
                    }
                }
            }
        } finally {
            $random.Dispose()
        }
    }

    $env:WHATSSIP_DATA_DIR = $data
    $env:WHATSSIP_BIND = '127.0.0.1'
    $env:WHATSSIP_FRITZ_IP = '127.0.0.1'
    $env:WHATSSIP_SIP_USER = '6001'
    $env:WHATSSIP_SIP_PORT = '5060'
    $env:WHATSSIP_WEB_PORT = '8443'
    $env:WHATSSIP_ADMIN_MODE = 'http'
    $env:WHATSSIP_SIP_MODE = 'udp-lab'

    # The preview starts on loopback. The optional settings file is local to this user.
    $settingsFile = Join-Path $data 'config\windows.json'
    if (Test-Path -LiteralPath $settingsFile) {
        $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json
        foreach ($entry in @{
            bind = 'WHATSSIP_BIND'
            sipPeer = 'WHATSSIP_FRITZ_IP'
            sipMode = 'WHATSSIP_SIP_MODE'
        }.GetEnumerator()) {
            $value = $settings.($entry.Key)
            if ($value) {
                [Environment]::SetEnvironmentVariable($entry.Value, $value, 'Process')
            }
        }
    }

    if ($env:WHATSSIP_SIP_MODE -eq 'udp-lab' -and $env:WHATSSIP_BIND -ne '127.0.0.1') {
        throw 'Configure a TLS certificate and set sipMode to tls before using a LAN binding.'
    }

    Write-Host "Dashboard: http://${env:WHATSSIP_BIND}:8443/"
    Write-Host "Initial admin password file: $(Join-Path $data 'secrets\admin-password')"
    & (Join-Path $PSScriptRoot 'whatssip.exe')
    if ($LASTEXITCODE -ne 0) {
        throw "WhatsSIP exited with code $LASTEXITCODE."
    }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    Read-Host 'Press Enter to close' | Out-Null
    exit 1
}
