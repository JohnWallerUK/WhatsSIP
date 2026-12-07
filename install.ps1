#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Menu', 'Install', 'Status', 'Restart', 'Dashboard', 'Remove', 'Purge', 'NetworkHelp')]
    [string] $Action = 'Menu'
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or $env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
    throw 'Run this script in 64-bit PowerShell on Windows.'
}

$installerVersion = [version]'0.1.12'
$installerUrl = 'https://github.com/JohnWallerUK/WhatsSIP/releases/download/v0.1.12-3/WhatsSIP.exe'
$installerHash = 'DDCDC8A3B311327D01DF123E16EA4AECC3FBFC42E3683209E402F1259F912B13'
$uninstallKey = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\WhatsSIP'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Open PowerShell as administrator to install, restart, or remove WhatsSIP.'
    }
}

function Invoke-WhatsSIPInstaller([string] $Operation) {
    Assert-Administrator
    $installed = Get-ItemProperty -LiteralPath $uninstallKey -ErrorAction SilentlyContinue
    if ($installed.DisplayVersion) {
        $installedVersion = $null
        if (-not [version]::TryParse($installed.DisplayVersion, [ref]$installedVersion) -or
            $installedVersion -gt $installerVersion) {
            throw 'Use the installer matching your installed WhatsSIP version for this operation.'
        }
    }

    if ($Operation -eq 'Install') {
        Write-Host 'WhatsSIP is experimental and uses an unofficial WhatsApp linked-device integration. It is independent of WhatsApp and Meta.'
        Write-Host 'WhatsApp can change or block unofficial integrations and may restrict linked accounts. Review the applicable WhatsApp terms at https://www.whatsapp.com/legal/terms-of-service.'
        Write-Host 'Only link an account you own or are authorised to use.'
        Write-Host 'WhatsSIP forwards call audio and caller ID to the configured SIP device. Use a trusted network and follow applicable privacy and consent requirements.'
        Write-Host 'Have the private IP address of your SIP phone or PBX ready for first-time setup.'
    }
    if ($Operation -eq 'Purge' -and (Read-Host 'Permanently delete settings and linked accounts? Type DELETE to continue') -cne 'DELETE') {
        Write-Host 'Purge cancelled.'
        return
    }

    $directory = Join-Path ([IO.Path]::GetTempPath()) ("whatssip-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $directory | Out-Null
    $installer = Join-Path $directory 'WhatsSIP.exe'
    try {
        Write-Host "Downloading WhatsSIP $installerVersion..."
        Invoke-WebRequest -UseBasicParsing -Uri $installerUrl -OutFile $installer
        if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ne $installerHash) {
            throw 'The installer checksum did not match. Setup was stopped.'
        }
        $arguments = switch ($Operation) {
            'Remove' { '/S'; '/REMOVE' }
            'Purge' { '/S'; '/PURGE' }
        }
        $launch = @{ FilePath = $installer; Wait = $true; PassThru = $true }
        if ($arguments) { $launch.ArgumentList = @($arguments) }
        Write-Host 'Launching the verified Windows installer...'
        $process = Start-Process @launch
        switch ($process.ExitCode) {
            0 { Write-Host 'Windows Setup finished.' }
            1 { throw 'Windows Setup failed. Open the installer directly to review its details.' }
            2 { Write-Host 'Windows Setup was cancelled.' }
            3010 { Write-Host 'Windows Setup finished. Restart Windows to complete cleanup.' }
            default { throw "Windows Setup returned exit code $($process.ExitCode)." }
        }
    } finally {
        try {
            [IO.File]::Delete($installer)
            [IO.Directory]::Delete($directory)
        } catch {
            Write-Warning "Windows Setup's temporary folder could not be fully cleaned up: $directory"
        }
    }
}

if ($Action -eq 'Menu') {
    Write-Host @'

WhatsSIP Setup for Windows

Administrator access is required for options 1, 3, 5 and 6.
For those options, right-click Windows PowerShell and choose Run as administrator,
then run this script again.

  1) Open the Windows installer
  2) Service status
  3) Restart WhatsSIP
  4) Open Dashboard for setup, backup or restore
  5) Uninstall and keep data
  6) Uninstall and delete data
  7) Optional fixed IP setup
  0) Exit

'@
    $Action = switch (Read-Host 'Choose an option') {
        '1' { 'Install' }
        '2' { 'Status' }
        '3' { 'Restart' }
        '4' { 'Dashboard' }
        '5' { 'Remove' }
        '6' { 'Purge' }
        '7' { 'NetworkHelp' }
        '0' { return }
        default { throw 'Choose an option from 0 to 7.' }
    }
}

switch ($Action) {
    'Status' {
        $services = @(Get-Service -Name WhatsSIP, WhatsSIPFirewall -ErrorAction SilentlyContinue)
        if ($services.Count) { $services | Select-Object Name, Status }
        else { Write-Host 'WhatsSIP services were not found.' }
    }
    'Restart' {
        Assert-Administrator
        if ((Read-Host 'Restart WhatsSIP and end any active call? [y/N]') -match '^(y|yes)$') {
            Restart-Service -Name WhatsSIP
            (Get-Service -Name WhatsSIP).WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
            Write-Host 'WhatsSIP is running.'
        }
    }
    'Dashboard' {
        $programs = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonPrograms)
        $shortcut = Join-Path $programs 'WhatsSIP\WhatsSIP Dashboard.url'
        if (-not (Test-Path -LiteralPath $shortcut -PathType Leaf)) {
            throw 'The Dashboard shortcut was not found. Finish Windows Setup first.'
        }
        Start-Process -FilePath $shortcut
    }
    'NetworkHelp' {
        Write-Host 'A fixed LAN address is optional. Reserve the current address in your router DHCP settings to keep it stable.'
        Write-Host 'To set a static address directly, open Settings > Network & internet and edit IP assignment for your adapter.'
        Write-Host 'After changing an address, review Set up a SIP device in the WhatsSIP Dashboard.'
    }
    { $_ -in 'Install', 'Remove', 'Purge' } { Invoke-WhatsSIPInstaller -Operation $Action }
}
