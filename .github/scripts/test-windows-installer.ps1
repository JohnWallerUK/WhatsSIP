$ErrorActionPreference = 'Stop'
$installer = Join-Path $env:RUNNER_TEMP 'whatssip-installer\WhatsSIP.exe'
$directory = Join-Path $env:ProgramFiles 'WhatsSIP'
$data = Join-Path $env:ProgramData 'WhatsSIP'
$shortcut = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\WhatsSIP\WhatsSIP Dashboard.url'
$ruleNames = 'WhatsSIP Web', 'WhatsSIP SIP', 'WhatsSIP Audio'
$peer = '192.0.2.2'

function Invoke-Installer([string[]] $Options, [int[]] $Expected = @(0)) {
    Write-Host "Running Windows Setup with options: $Options"
    $process = Start-Process -FilePath $installer -ArgumentList (@('/S') + $Options) -Wait -PassThru
    if ($process.ExitCode -notin $Expected) {
        throw "Unexpected installer exit code $($process.ExitCode). Expected $Expected."
    }
}

function Assert-ServiceRunning {
    foreach ($service in Get-Service -Name WhatsSIP, WhatsSIPFirewall) {
        if ($service.Status -ne 'Running') { throw "$($service.Name) failed to start." }
    }
}

try {
    Invoke-Installer -Expected @(11)
    Invoke-Installer -Options @("/SIPPEER=$peer") -Expected @(10)
    if (Get-Service -Name WhatsSIP, WhatsSIPFirewall -ErrorAction SilentlyContinue) {
        throw 'Invalid fresh install registered a service.'
    }

    $peer = '192.168.99.42'
    $dashboardBlocker = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, 8443)
    try {
        $dashboardBlocker.ExclusiveAddressUse = $true
        $dashboardBlocker.Start()
        Invoke-Installer -Options @("/SIPPEER=$peer")
    } finally {
        $dashboardBlocker.Stop()
    }
    Assert-ServiceRunning
    $firewall = Get-CimInstance -ClassName Win32_Service -Filter "Name='WhatsSIPFirewall'"
    $expectedHelper = '"' + (Join-Path $directory 'whatssip.exe') + '" --firewall-service '
    if (-not $firewall.PathName.StartsWith($expectedHelper, [StringComparison]::OrdinalIgnoreCase) -or
        $firewall.StartName -ne 'LocalSystem') {
        throw 'Firewall service is not running from the protected application folder as LocalSystem.'
    }
    if (Test-Path -LiteralPath (Join-Path $env:ProgramData 'WhatsSIP Firewall')) {
        throw 'Setup created the obsolete firewall directory.'
    }
    $rules = @(Get-NetFirewallRule -Name $ruleNames)
    if ($rules.Count -ne 3) { throw 'Expected three managed firewall rules.' }
    $remote = (Get-NetFirewallRule -Name 'WhatsSIP SIP' | Get-NetFirewallAddressFilter).RemoteAddress
    if (@($remote).Count -ne 1 -or $remote -ne $peer) { throw 'SIP firewall scope does not match the configured peer.' }

    $url = (Get-Content -LiteralPath $shortcut | Where-Object { $_ -like 'URL=*' }).Substring(4).TrimEnd('/')
    if (([uri]$url).Host -ne 'localhost') { throw 'Dashboard shortcut must use localhost.' }
    $dashboardPort = ([uri]$url).Port
    if ($dashboardPort -lt 18443 -or $dashboardPort -gt 18482) {
        throw "Dashboard shortcut does not use an alternate port: $dashboardPort."
    }
    $webPort = (Get-NetFirewallRule -Name 'WhatsSIP Web' | Get-NetFirewallPortFilter).LocalPort
    if ($webPort -ne $dashboardPort.ToString()) { throw 'Dashboard firewall rule did not use the alternate port.' }
    $login = "$url/login"
    $page = Invoke-WebRequest -Uri $login -SessionVariable browser
    $token = [regex]::Match($page.Content, 'name="token" value="([^"]+)"').Groups[1].Value
    if (-not $token) { throw 'No form token on the installed Dashboard login page.' }
    $code = & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$directory\service.ps1" -Action ReadSetupCode
    if ($LASTEXITCODE -ne 0 -or $code -notmatch '^[0-9a-f]{64}$') { throw 'Could not read the disposable setup code.' }
    $password = 'CI-only disposable Windows Dashboard password'
    $setup = Invoke-WebRequest -Uri $login -Method Post -WebSession $browser -Body @{
        token = $token; 'setup-code' = $code; replacement = $password; confirmation = $password
    }
    if ($setup.Content -notmatch 'Admin password created') { throw 'Password setup did not complete.' }
    $invalid = Invoke-WebRequest -Uri $login -Method Post -WebSession $browser -SkipHttpErrorCheck -Body @{
        token = $token; password = "$password-wrong"
    }
    if ($invalid.StatusCode -ne 401) { throw 'Dashboard did not reject an incorrect password.' }

    $key = Join-Path $data 'secrets\session-key'
    $keyHash = (Get-FileHash -LiteralPath $key).Hash
    Invoke-Installer
    Assert-ServiceRunning
    if ((Get-FileHash -LiteralPath $key).Hash -ne $keyHash) { throw 'Reinstall changed the session key.' }
    $page = Invoke-WebRequest -Uri $login -SessionVariable browser
    $token = [regex]::Match($page.Content, 'name="token" value="([^"]+)"').Groups[1].Value
    if (-not $token) { throw 'No form token after reinstall.' }
    $dashboard = Invoke-WebRequest -Uri $login -Method Post -WebSession $browser -Body @{ token = $token; password = $password }
    $version = (Get-Content -LiteralPath 'VERSION' -Raw).Trim()
    if (-not $dashboard.Content.Contains("WhatsSIP v$version")) { throw 'Authenticated Dashboard version did not match the candidate.' }

    # Simulate a saved LAN address that no longer belongs to the computer.
    $serviceKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\WhatsSIP'
    $networkEnvironment = (Get-ItemProperty -LiteralPath $serviceKey).Environment
    $offlineEnvironment = @($networkEnvironment | Where-Object { $_ -notmatch '^WHATSSIP_(BIND|SIP_PEER_IP)=' })
    $offlineEnvironment += @('WHATSSIP_BIND=172.31.255.253', 'WHATSSIP_SIP_PEER_IP=172.31.255.254')
    try {
        Stop-Service -Name WhatsSIP
        New-ItemProperty -LiteralPath $serviceKey -Name Environment -PropertyType MultiString -Value ([string[]]$offlineEnvironment) -Force | Out-Null
        Start-Service -Name WhatsSIP
        $deadline = (Get-Date).AddSeconds(30)
        do {
            $active = Get-Content -LiteralPath "$data\runtime.json" -Raw -ErrorAction SilentlyContinue
            if ($active -and ($active | ConvertFrom-Json).bind -eq '127.0.0.1') { break }
            Start-Sleep -Seconds 1
        } while ((Get-Date) -lt $deadline)
        if (-not $active -or ($active | ConvertFrom-Json).bind -ne '127.0.0.1') {
            throw 'An unavailable LAN address did not put WhatsSIP into loopback mode.'
        }
        $null = Invoke-WebRequest -Uri $login -TimeoutSec 10
        if (Get-NetFirewallRule -Name $ruleNames -ErrorAction SilentlyContinue) {
            throw 'Loopback fallback left LAN firewall rules in place.'
        }
    } finally {
        Stop-Service -Name WhatsSIP -ErrorAction SilentlyContinue
        New-ItemProperty -LiteralPath $serviceKey -Name Environment -PropertyType MultiString -Value ([string[]]$networkEnvironment) -Force | Out-Null
    }
    Invoke-Installer -Options @('/REMOVE') -Expected @(0, 3010)
    if (-not (Test-Path -LiteralPath "$data\state\session.db")) { throw 'Remove did not retain the session database.' }
    if (Get-Service -Name WhatsSIP, WhatsSIPFirewall -ErrorAction SilentlyContinue) { throw 'Remove left a service.' }
    if (Get-NetFirewallRule -Name $ruleNames -ErrorAction SilentlyContinue) { throw 'Remove left a firewall rule.' }
    Invoke-Installer -Options @('/PURGE') -Expected @(0, 3010)
    if (Test-Path -LiteralPath $data) { throw 'Purge did not delete the application data.' }
    if (Test-Path -LiteralPath $shortcut) { throw 'Purge left the Dashboard shortcut.' }
} catch {
    Write-Host "Windows installer smoke test failed. Service and Dashboard state follow."
    Get-Service -Name WhatsSIP, WhatsSIPFirewall -ErrorAction SilentlyContinue
    Get-Content -LiteralPath "$directory\dashboard.ini.error" -ErrorAction SilentlyContinue
    Get-Content -LiteralPath "$data\whatssip.log" -Tail 40 -ErrorAction SilentlyContinue
    Get-WinEvent -FilterHashtable @{LogName = 'System'; ProviderName = 'Service Control Manager'; StartTime = (Get-Date).AddMinutes(-5)} -ErrorAction SilentlyContinue |
        Where-Object Message -Match 'WhatsSIP' | Select-Object -First 10 Id, Message | Format-List
    throw
}
