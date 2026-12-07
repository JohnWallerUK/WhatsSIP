param(
    [Parameter(Mandatory)]
    [ValidateSet('Prepare', 'Install', 'Remove', 'Purge', 'Diagnostics', 'ReadSetupCode', 'ValidateNetwork')]
    [string] $Action,

    [string] $NetworkSettingsFile,

    [string] $SetupResultFile,
    [string] $InstallDirectory
)

$ErrorActionPreference = 'Stop'
trap {
    if ($SetupResultFile) {
        $failure = "Line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
        try { [IO.File]::WriteAllText("$SetupResultFile.error", $failure) } catch { }
    }
    break
}
function Read-PrivateIPv4([string] $text) {
    $parsed = $null
    if ($text -notmatch '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' -or
        -not [Net.IPAddress]::TryParse($text, [ref]$parsed) -or
        $parsed.IPAddressToString -cne $text -or $parsed.AddressFamily -ne 'InterNetwork') {
        throw 'SIP network settings require private IPv4 addresses.'
    }
    return $parsed
}

function Resolve-SIPListeningAddress([Net.IPAddress] $device) {
    $socket = [Net.Sockets.UdpClient]::new([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        $socket.Connect($device, 5060)
        $address = $socket.Client.LocalEndPoint.Address.IPAddressToString
    } catch {
        throw 'Windows could not find a network route to the SIP device. Check its IP address and network connection.'
    } finally {
        $socket.Dispose()
    }
    return (Read-PrivateIPv4 $address)
}

function Resolve-SIPDeviceNetwork([string] $deviceIP) {
    $peer = Read-PrivateIPv4 $deviceIP.Trim()
    $bind = Resolve-SIPListeningAddress $peer
    if ($bind.Equals($peer)) {
        throw 'Enter the IP address of the SIP device or PBX.'
    }
    return @{ Bind = $bind; Peer = $peer }
}

function Find-FreeInstallSipPort([Net.IPAddress] $address, [switch] $AlternateOnly) {
    $ports = @(15061..15100)
    if (-not $AlternateOnly) { $ports = @(5060) + $ports }
    foreach ($port in $ports) {
        $socket = [Net.Sockets.Socket]::new(
            [Net.Sockets.AddressFamily]::InterNetwork,
            [Net.Sockets.SocketType]::Dgram,
            [Net.Sockets.ProtocolType]::Udp)
        try {
            $socket.ExclusiveAddressUse = $true
            $socket.Bind([Net.IPEndPoint]::new($address, $port))
            return $port
        } catch [Net.Sockets.SocketException] {
            if ($_.Exception.SocketErrorCode -notin @(
                [Net.Sockets.SocketError]::AddressAlreadyInUse,
                [Net.Sockets.SocketError]::AccessDenied
            )) { throw }
        } finally {
            $socket.Dispose()
        }
    }
    throw 'SIP port 5060 is unavailable and no alternate UDP port between 15061 and 15100 is free.'
}

function Find-FreeInstallWebPort([switch] $AlternateOnly) {
    $ports = @(18443..18482)
    if (-not $AlternateOnly) { $ports = @(8443) + $ports }
    foreach ($port in $ports) {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Any, $port)
        try {
            $listener.ExclusiveAddressUse = $true
            $listener.Start()
            return $port
        } catch [Net.Sockets.SocketException] {
            if ($_.Exception.SocketErrorCode -notin @(
                [Net.Sockets.SocketError]::AddressAlreadyInUse,
                [Net.Sockets.SocketError]::AccessDenied
            )) { throw }
        } finally {
            $listener.Stop()
        }
    }
    throw 'Dashboard port 8443 is unavailable and no alternate TCP port between 18443 and 18482 is free.'
}

if ($Action -eq 'ValidateNetwork') {
    if (-not $NetworkSettingsFile) { throw 'Enter the SIP device IP address.' }
    $null = Resolve-SIPDeviceNetwork ([IO.File]::ReadAllText($NetworkSettingsFile, [Text.Encoding]::Unicode))
    exit 0
}

$name = 'WhatsSIP'
$legacyName = 'WhatsSIPPersonal'
$firewallName = 'WhatsSIPFirewall'
$firewallService = Get-Service -Name $firewallName -ErrorAction SilentlyContinue
$existing = Get-Service -Name $name -ErrorAction SilentlyContinue
$legacyService = Get-Service -Name $legacyName -ErrorAction SilentlyContinue
$programData = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
$data = Join-Path $programData 'WhatsSIP'
$legacyData = Join-Path $programData 'Waller.UK\WhatsSIP Personal'
$firewallDirectory = Join-Path $programData 'WhatsSIP Firewall'

function Initialize-WindowsSecretProtection {
    Add-Type -AssemblyName System.Security
}

function Read-WindowsSecret([string] $path) {
    $encoded = [IO.File]::ReadAllText($path).Trim()
    if (-not $encoded.StartsWith('dpapi:v1:', [StringComparison]::Ordinal)) {
        return $encoded
    }
    $ciphertext = [Convert]::FromBase64String($encoded.Substring('dpapi:v1:'.Length))
    $plain = [Security.Cryptography.ProtectedData]::Unprotect($ciphertext, $null, [Security.Cryptography.DataProtectionScope]::LocalMachine)
    try {
        return [Text.Encoding]::UTF8.GetString($plain)
    } finally {
        [Array]::Clear($plain, 0, $plain.Length)
    }
}

function Write-WindowsSecret([string] $path, [string] $value) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($value)
    try {
        $ciphertext = [Security.Cryptography.ProtectedData]::Protect($bytes, $null, [Security.Cryptography.DataProtectionScope]::LocalMachine)
    } finally {
        [Array]::Clear($bytes, 0, $bytes.Length)
    }
    $encoded = 'dpapi:v1:' + [Convert]::ToBase64String($ciphertext)
    $temporary = $path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temporary, $encoded, [Text.Encoding]::ASCII)
        if (Test-Path -LiteralPath $path) {
            [IO.File]::Replace($temporary, $path, [NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $path)
        }
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    }
}

if ($Action -eq 'ReadSetupCode') {
    $setupFile = Join-Path $data 'secrets\admin-setup-code'
    if (Test-Path -LiteralPath $setupFile -PathType Leaf) {
        Initialize-WindowsSecretProtection
        $setupCode = Read-WindowsSecret $setupFile
        if ($setupCode -notmatch '\A[0-9a-f]{64}\z') { throw 'Invalid Dashboard setup credential.' }
        [Console]::Write($setupCode)
    }
    exit
}

if ($Action -eq 'Diagnostics') {
    Get-Service -Name $name, $firewallName, $legacyName -ErrorAction SilentlyContinue | Select-Object Name, Status, StartType
    Write-Output "Service log: $(Join-Path $data 'whatssip.log')"
    Write-Output "Data directory exists: $(Test-Path -LiteralPath $data -PathType Container)"
    exit
}

function Stop-WhatsSIPService($service) {
    if ($service -and $service.Status -ne 'Stopped') {
        $process = $null
        try {
            $name = $service.Name
            $record = Get-CimInstance Win32_Service -Filter "Name='$name'" -OperationTimeoutSec 3
            if ($record.ProcessId -gt 0) {
                $process = Get-Process -Id $record.ProcessId -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Verbose 'Could not look up the service process before stopping it.'
        }
        Stop-Service -Name $service.Name
        $service.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
        if ($process) {
            Wait-Process -InputObject $process -Timeout 8 -ErrorAction SilentlyContinue
        }
    }
}

function Remove-WhatsSIPService($service) {
    if ($service) {
        Stop-WhatsSIPService $service
        & sc.exe delete $service.Name
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove the WhatsSIP service.' }
    }
}

function Assert-NoLinkedData([string] $path) {
    $directory = Get-Item -LiteralPath $path -Force
    if (($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ($directory.Parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'A WhatsSIP data directory is a junction or symbolic link.'
    }
    $linked = Get-ChildItem -LiteralPath $path -Recurse -Force -Attributes ReparsePoint |
        Select-Object -First 1
    if ($linked) { throw 'A WhatsSIP data entry is a junction or symbolic link.' }
}

function Set-ServiceDirectorySecurity([string] $path, [string] $sddl) {
    $security = New-Object System.Security.AccessControl.DirectorySecurity
    $security.SetSecurityDescriptorSddlForm($sddl, [Security.AccessControl.AccessControlSections]::Access)
    $directory = [IO.DirectoryInfo]::new($path)
    $security.SetAccessRuleProtection($true, $false)
    $access = [Security.AccessControl.AccessControlSections]::Access
    if ($PSVersionTable.PSEdition -eq 'Core') {
        [IO.FileSystemAclExtensions]::SetAccessControl($directory, $security)
        $applied = [IO.FileSystemAclExtensions]::GetAccessControl($directory, $access)
    } else {
        $directory.SetAccessControl($security)
        $applied = $directory.GetAccessControl($access)
    }
    if (-not $applied.AreAccessRulesProtected) {
        throw 'Windows did not apply the protected permissions for a WhatsSIP service directory.'
    }
}
function Assert-ProtectedInstallPath([string] $path) {
    $programFiles = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    if ($path -ine (Join-Path $programFiles 'WhatsSIP')) {
        throw 'WhatsSIP must install in its protected Program Files directory.'
    }
    if (Test-Path -LiteralPath $path) { Assert-NoLinkedData $path }
}

function Remove-ObsoleteFirewallFiles {
    if (-not (Test-Path -LiteralPath $firewallDirectory)) { return }
    Assert-NoLinkedData $firewallDirectory
    foreach ($file in @('whatssip-firewall.exe', 'firewall.ps1')) {
        $path = Join-Path $firewallDirectory $file
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
    }
    if (-not (Get-ChildItem -LiteralPath $firewallDirectory -Force | Select-Object -First 1)) {
        Remove-Item -LiteralPath $firewallDirectory
    }
}

if ($Action -eq 'Prepare') {
    Stop-WhatsSIPService $existing
    Stop-WhatsSIPService $legacyService
    Stop-WhatsSIPService $firewallService
    Assert-ProtectedInstallPath $InstallDirectory
    $null = New-Item -ItemType Directory -Force -Path $InstallDirectory
    Set-ServiceDirectorySecurity $InstallDirectory 'D:P(A;OICI;FA;;;BA)(A;OICI;FA;;;SY)(A;OICI;GRGX;;;BU)(A;OICI;GRGX;;;LS)'
    & icacls.exe $InstallDirectory /setowner '*S-1-5-32-544' /Q
    if ($LASTEXITCODE -ne 0) { throw 'Could not secure the WhatsSIP application directory owner.' }
    if (Get-ChildItem -LiteralPath $InstallDirectory -Force | Select-Object -First 1) {
        $children = Join-Path $InstallDirectory '*'
        & icacls.exe $children /setowner '*S-1-5-32-544' /T /Q
        if ($LASTEXITCODE -ne 0) { throw 'Could not secure existing WhatsSIP application file ownership.' }
        & icacls.exe $children /reset /T /Q
        if ($LASTEXITCODE -ne 0) { throw 'Could not protect existing WhatsSIP application files.' }
    }
    exit
}

if ($Action -eq 'Remove' -or $Action -eq 'Purge') {
    Remove-WhatsSIPService $existing
    Remove-WhatsSIPService $legacyService
    Remove-WhatsSIPService $firewallService
    Remove-ObsoleteFirewallFiles
    if ($Action -eq 'Purge') {
        foreach ($path in @($data, $legacyData)) {
            if (Test-Path -LiteralPath $path) {
                Assert-NoLinkedData $path
                Remove-Item -LiteralPath $path -Recurse -Force
            }
        }
    }
    exit
}

$hasData = Test-Path -LiteralPath $data -PathType Container
$migrate = -not $hasData -and (Test-Path -LiteralPath $legacyData -PathType Container)
$existingRoot = if ($migrate) { $legacyData } else { $data }
if (-not $NetworkSettingsFile -and -not (Test-Path -LiteralPath (Join-Path $existingRoot 'state\session.db') -PathType Leaf)) {
    throw 'Fresh setup requires the SIP device or PBX IP address. Run interactive setup to enter it.'
}
foreach ($path in @($data, $legacyData)) {
    if (Test-Path -LiteralPath $path) {
        Assert-NoLinkedData $path
    }
}

$serviceDirectorySddl = 'D:P(A;OICI;FA;;;BA)(A;OICI;FA;;;SY)(A;OICI;0x1301bf;;;LS)'

if ($migrate) {
    $stagedPath = Join-Path $programData ("WhatsSIP.migrate." + [Guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $stagedPath
    try {
        Set-ServiceDirectorySecurity $stagedPath $serviceDirectorySddl
        & robocopy.exe $legacyData $stagedPath /E /COPY:DAT /DCOPY:DAT /XJ /R:0 /W:0 /NFL /NDL /NJH /NJS /NP
        if ($LASTEXITCODE -ge 8) { throw 'Could not copy the retained legacy data.' }
        [IO.Directory]::Move($stagedPath, $data)
    } finally {
        if (Test-Path -LiteralPath $stagedPath) {
            Remove-Item -LiteralPath $stagedPath -Recurse -Force
        }
    }
} else {
    $null = New-Item -ItemType Directory -Force -Path $data
    Set-ServiceDirectorySecurity $data $serviceDirectorySddl
}

foreach ($namePart in @('secrets', 'config', 'state', 'tls')) {
    $directory = New-Item -ItemType Directory -Force -Path (Join-Path $data $namePart)
    if (($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'A service data folder is a junction or symbolic link.'
    }
}

$bindAddress = $null
$peerAddress = $null
$additionalPeers = @()
if ($NetworkSettingsFile) {
    try {
        $network = [IO.File]::ReadAllLines($NetworkSettingsFile, [Text.Encoding]::Unicode)
    } finally {
        Remove-Item -LiteralPath $NetworkSettingsFile -Force
    }
    if ($network.Length -eq 1) {
        $device = Resolve-SIPDeviceNetwork $network[0]
        $bindAddress = $device.Bind
        $peerAddress = $device.Peer
    } elseif ($network.Length -in @(2, 3)) {
        $bindAddress = Read-PrivateIPv4 $network[0]
        $peerAddress = Read-PrivateIPv4 $network[1]
    } else {
        throw 'Enter the private IPv4 address of your SIP device or PBX.'
    }
    if ($network.Length -eq 3) {
        foreach ($value in ($network[2] -split '[,; ]+' | Where-Object { $_ })) {
            $extra = Read-PrivateIPv4 $value
            if ($extra.Equals($bindAddress)) { throw 'An additional SIP device cannot be this PC.' }
            if (-not $extra.Equals($peerAddress) -and $extra.IPAddressToString -notin $additionalPeers) {
                $additionalPeers += $extra.IPAddressToString
            }
        }
    }
    if ($additionalPeers.Count -gt 20) { throw 'Enter at most 20 additional SIP devices.' }
    $localAddresses = [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object OperationalStatus -eq 'Up' |
        ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
        ForEach-Object { $_.Address.IPAddressToString }
    if ($bindAddress.IPAddressToString -notin $localAddresses -or $bindAddress.Equals($peerAddress)) {
        throw 'Choose an IPv4 address assigned to this PC and a different address for the SIP device.'
    }
}

Initialize-WindowsSecretProtection
foreach ($secret in @('session-key', 'sip-password', 'admin-password', 'admin-setup-code')) {
    $file = Join-Path $data "secrets\$secret"
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        $raw = [IO.File]::ReadAllText($file).Trim()
        if (-not $raw.StartsWith('dpapi:v1:', [StringComparison]::Ordinal)) {
            Write-WindowsSecret $file $raw
        }
    }
}

$sessionFile = Join-Path $data 'state\session.db'
$installSipPort = $null
$installWebPort = $null
if ($bindAddress -and -not $existing -and -not $legacyService -and
    -not (Test-Path -LiteralPath $sessionFile -PathType Leaf)) {
    $installSipPort = Find-FreeInstallSipPort $bindAddress
    $webPort = Find-FreeInstallWebPort
    if ($webPort -ne 8443) {
        $installWebPort = $webPort
        Write-Output "Default Dashboard port 8443 is in use. WhatsSIP will use TCP port $installWebPort."
    }
    if ($installSipPort -ne 5060) {
        Write-Output "Default SIP port 5060 is in use. WhatsSIP will use UDP port $installSipPort."
    }
}
if (Test-Path -LiteralPath $sessionFile -PathType Leaf) {
    $keyFile = Join-Path $data 'secrets\session-key'
    if (-not (Test-Path -LiteralPath $keyFile -PathType Leaf)) {
        throw 'The retained WhatsSIP database has no session key. Keep the existing files and restore an encrypted Dashboard backup into a fresh installation.'
    }
    if ((Read-WindowsSecret $keyFile) -notmatch '\A[0-9a-fA-F]{64}\z') {
        throw 'The retained WhatsSIP database has an invalid session key. The database has been left in place.'
    }
}
Write-Output 'WhatsSIP data directory prepared.'
$adminPasswordFile = Join-Path $data 'secrets\admin-password'
if (-not (Test-Path -LiteralPath (Join-Path $data 'state\session.db'))) {
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $initialSecrets = @('session-key', 'sip-password')
        if (-not (Test-Path -LiteralPath $adminPasswordFile)) { $initialSecrets += 'admin-setup-code' }
        foreach ($secret in $initialSecrets) {
            $file = Join-Path $data "secrets\$secret"
            if (-not (Test-Path -LiteralPath $file)) {
                $bytes = New-Object byte[] 32
                $rng.GetBytes($bytes)
                $text = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
                Write-WindowsSecret $file $text
            }
        }
    } finally {
        $rng.Dispose()
    }
}

$registeredMain = $false
$registeredFirewall = $false
try {
    Write-Output 'Registering the WhatsSIP Windows service.'
    if (-not $InstallDirectory) { throw 'The Windows installer must supply the installed application directory.' }
    $exe = Join-Path $InstallDirectory 'whatssip.exe'
    Assert-ProtectedInstallPath $InstallDirectory
    if (-not (Test-Path -LiteralPath (Join-Path $InstallDirectory 'firewall.ps1') -PathType Leaf)) {
        throw 'The installed Windows Firewall script is missing.'
    }
    $helperCommand = '\"{0}\" --firewall-service \"{0}\"' -f $exe
    $helperVerb = if ($firewallService) { 'config' } else { 'create' }
    & sc.exe $helperVerb $firewallName binPath= $helperCommand start= auto obj= 'LocalSystem' DisplayName= 'WhatsSIP Firewall'
    if ($LASTEXITCODE -ne 0) { throw 'Could not register the WhatsSIP Firewall service.' }
    $registeredFirewall = $true
    $command = '\"{0}\" --service' -f $exe
    $verb = if ($existing) { 'config' } else { 'create' }
    & sc.exe $verb $name binPath= $command start= auto depend= $firewallName obj= 'NT AUTHORITY\LocalService' DisplayName= 'WhatsSIP'
    if ($LASTEXITCODE -ne 0) { throw 'Could not register the WhatsSIP service.' }
    $registeredMain = $true
    $legacyRegistry = "HKLM:\SYSTEM\CurrentControlSet\Services\$legacyName"
    $newRegistry = "HKLM:\SYSTEM\CurrentControlSet\Services\$name"
    if ($legacyService -and -not $existing) {
        $legacyEnvironment = (Get-ItemProperty -LiteralPath $legacyRegistry -ErrorAction SilentlyContinue).Environment
        $networkSettings = @($legacyEnvironment | Where-Object {
            $_ -match '^WHATSSIP_(BIND|SIP_PEER_IP|FRITZ_IP|SIP_PORT|WEB_PORT|SIP_USER|SIP_MODE|ADMIN_MODE|SIP_LAB_MD5)='
        })
        if ($networkSettings.Count) {
            New-ItemProperty -LiteralPath $newRegistry -Name Environment -PropertyType MultiString -Value ([string[]]$networkSettings) -Force | Out-Null
        }
    }
    if ($bindAddress) {
        $retained = @((Get-ItemProperty -LiteralPath $newRegistry -ErrorAction SilentlyContinue).Environment |
            Where-Object { $_ -notmatch '^WHATSSIP_(BIND|SIP_PEER_IP|FRITZ_IP|ADDITIONAL_SIP_PEERS)=' })
        $updated = $retained + @("WHATSSIP_BIND=$bindAddress", "WHATSSIP_SIP_PEER_IP=$peerAddress")
        New-ItemProperty -LiteralPath $newRegistry -Name Environment -PropertyType MultiString -Value ([string[]]$updated) -Force | Out-Null
    }
    $currentEnvironment = @((Get-ItemProperty -LiteralPath $newRegistry -ErrorAction SilentlyContinue).Environment |
        Where-Object { $_ -and $_ -notmatch '^WHATSSIP_(MANAGED_FIREWALL|DATA_DIR)=' })
    if ($installSipPort) {
        $currentEnvironment = @($currentEnvironment | Where-Object { $_ -notmatch '^WHATSSIP_SIP_PORT=' })
        $currentEnvironment += "WHATSSIP_SIP_PORT=$installSipPort"
    }
    if ($installWebPort) {
        $currentEnvironment = @($currentEnvironment | Where-Object { $_ -notlike 'WHATSSIP_WEB_PORT=*' })
        $currentEnvironment += "WHATSSIP_WEB_PORT=$installWebPort"
    }
    $currentEnvironment += @('WHATSSIP_MANAGED_FIREWALL=1', "WHATSSIP_DATA_DIR=$data")
    New-ItemProperty -LiteralPath $newRegistry -Name Environment -PropertyType MultiString -Value ([string[]]$currentEnvironment) -Force | Out-Null
    $runtimeFile = Join-Path $data 'runtime.json'
    if (Test-Path -LiteralPath $runtimeFile) {
        Remove-Item -LiteralPath $runtimeFile -Force
    }
    Write-Output 'Starting the WhatsSIP Windows service.'
    & sc.exe failureflag $name 0
    if ($LASTEXITCODE -ne 0) { throw 'Could not suspend recovery during startup verification.' }
    Start-Service -Name $firewallName
    (Get-Service -Name $firewallName).WaitForStatus('Running', [TimeSpan]::FromSeconds(15))
    while ($true) {
        $startFailure = $null
        try { Start-Service -Name $name } catch { $startFailure = $_ }
        $deadline = [DateTime]::UtcNow.AddSeconds(65)
        do {
            $service = Get-CimInstance -ClassName Win32_Service -Filter "Name='$name'" -OperationTimeoutSec 3
            if ((Get-Service -Name $firewallName).Status -ne 'Running') {
                throw "WhatsSIP Firewall stopped during startup. See $data\whatssip.log."
            }
            if ($service.State -eq 'Stopped') { break }
            if ($startFailure) { throw $startFailure }
            if (Test-Path -LiteralPath $runtimeFile) {
                $runtime = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
                if ($service.State -eq 'Running' -and $service.ProcessId -eq $runtime.pid) {
                    Write-Output 'The dashboard listener and Windows Firewall are ready.'
                    $transport = if ($runtime.sipProtocol -eq 'udp') { 'UDP' } else { 'TCP' }
                    Write-Output "SIP server: $($runtime.bind):$($runtime.sipPort) ($transport)."
                    if ($SetupResultFile) {
                        $scheme = if ($runtime.adminMode -like 'https*') { 'https' } else { 'http' }
                        [IO.File]::WriteAllLines($SetupResultFile, @('[Dashboard]', "URL=${scheme}://localhost:$($runtime.webPort)/"), [Text.Encoding]::ASCII)
                    }
                    & sc.exe failure $name reset= 86400 actions= restart/5000/restart/10000/restart/30000
                    if ($LASTEXITCODE -ne 0) { throw 'Could not configure Windows service recovery.' }
                    & sc.exe failureflag $name 1
                    if ($LASTEXITCODE -ne 0) { throw 'Could not enable Windows service recovery.' }
                    Remove-WhatsSIPService $legacyService
                    try { Remove-ObsoleteFirewallFiles }
                    catch { Write-Warning 'Previous firewall files could not be removed. Use Remove to retry cleanup.' }
                    exit 0
                }
            }
            Start-Sleep -Seconds 1
        } while ([DateTime]::UtcNow -lt $deadline)

        if ($service.State -ne 'Stopped') {
            throw "The service did not open the dashboard. See $data\whatssip.log."
        }
        # Only a fresh install may change ports. Each listener gets at most one retry.
        if ($service.ExitCode -eq 1066 -and $service.ServiceSpecificExitCode -eq 2 -and $installSipPort -eq 5060) {
            $installSipPort = Find-FreeInstallSipPort $bindAddress -AlternateOnly
            Write-Output "The WhatsSIP service could not use UDP port 5060. Retrying on port $installSipPort."
            $currentEnvironment = @($currentEnvironment | Where-Object { $_ -notlike 'WHATSSIP_SIP_PORT=*' })
            $currentEnvironment += "WHATSSIP_SIP_PORT=$installSipPort"
        } elseif ($service.ExitCode -eq 1066 -and $service.ServiceSpecificExitCode -eq 3 -and
            $installSipPort -and -not $installWebPort -and -not ($currentEnvironment -like 'WHATSSIP_WEB_PORT=*')) {
            $installWebPort = Find-FreeInstallWebPort -AlternateOnly
            Write-Output "The WhatsSIP Dashboard could not use TCP port 8443. Retrying on port $installWebPort."
            $currentEnvironment += "WHATSSIP_WEB_PORT=$installWebPort"
        } else {
            throw "WhatsSIP startup stopped (Windows exit $($service.ExitCode), service exit $($service.ServiceSpecificExitCode)). See $data\whatssip.log."
        }
        New-ItemProperty -LiteralPath $newRegistry -Name Environment -PropertyType MultiString -Value ([string[]]$currentEnvironment) -Force | Out-Null
    }
} catch {
    $setupError = $_
    foreach ($entry in @(
        @{ Name = $name; Registered = $registeredMain; Existing = $existing },
        @{ Name = $firewallName; Registered = $registeredFirewall; Existing = $firewallService }
    )) {
        if (-not $entry.Registered) { continue }
        try {
            $service = Get-Service -Name $entry.Name -ErrorAction SilentlyContinue
            if ($entry.Existing) { Stop-WhatsSIPService $service }
            else { Remove-WhatsSIPService $service }
        } catch {
            Write-Warning "Could not clean up $($entry.Name): $_"
        }
    }
    throw $setupError
}
