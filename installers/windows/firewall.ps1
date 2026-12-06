# Run from the elevated installer. Scope the rules to the installed binary.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Install', 'Remove')]
    [string] $Action,

    [Parameter(Mandatory)]
    [ValidateSet('Personal', 'Business')]
    [string] $Edition,

    [string] $Program,

    [ValidateRange(1024, 65535)]
    [int] $WebPort = 8443,

    [ValidateRange(1024, 65535)]
    [int] $SipPort = 5060,

    [ValidateSet('TCP', 'UDP')]
    [string] $SipProtocol = 'TCP',

    [ipaddress] $SipPeer,

    [ipaddress] $BindAddress,

    [string] $AdditionalSipPeerList
)

$ErrorActionPreference = 'Stop'
$group = if ($Edition -eq 'Business') { 'WhatsSIP Business' } else { 'WhatsSIP' }
$legacyGroup = "Waller.UK WhatsSIP $Edition"
$peerAddress = if ($SipPeer) { $SipPeer.IPAddressToString } else { '127.0.0.1' }
$approvedPeers = @($peerAddress) + @($AdditionalSipPeerList -split ',' | Where-Object { $_ } | ForEach-Object { ([ipaddress]$_).IPAddressToString })
$approvedPeers = @($approvedPeers | Select-Object -Unique)
$localAddress = if ($BindAddress) { $BindAddress.IPAddressToString } else { '127.0.0.1' }
$rules = @(
    @{ Name = "$group Web"; Protocol = 'TCP'; LocalPort = [string]$WebPort; Remote = 'LocalSubnet' },
    @{ Name = "$group SIP"; Protocol = $SipProtocol; LocalPort = [string]$SipPort; Remote = $approvedPeers },
    @{ Name = "$group Audio"; Protocol = 'UDP'; LocalPort = '17000-17015'; Remote = $approvedPeers }
)

function Remove-WhatsSIPFirewallRules([string[]] $ruleGroups) {
    $ruleNames = foreach ($ruleGroup in $ruleGroups) {
        foreach ($suffix in @('Web', 'SIP', 'Audio')) {
            "$ruleGroup $suffix"
        }
    }
    $existing = @(Get-NetFirewallRule -PolicyStore PersistentStore -Name $ruleNames -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        $existing | Remove-NetFirewallRule
    }
}

if ($Action -eq 'Remove') {
    Remove-WhatsSIPFirewallRules @($group, $legacyGroup)
    return
}

$binary = Get-Item -LiteralPath $Program
if ($binary.PSIsContainer -or $binary.Extension -ne '.exe') {
    throw 'The installed WhatsSIP executable path is required.'
}
if ($WebPort -eq $SipPort -or
    ($WebPort -ge 17000 -and $WebPort -le 17015) -or
    ($SipPort -ge 17000 -and $SipPort -le 17015)) {
    throw 'Use distinct SIP and web ports outside the audio range.'
}

$added = @()
try {
    foreach ($rule in $rules) {
        $existing = Get-NetFirewallRule -PolicyStore PersistentStore -Name $rule.Name -ErrorAction SilentlyContinue
        if ($existing) {
            Set-NetFirewallRule -InputObject $existing -Direction Inbound -Action Allow -Enabled True `
                -Profile Private -Program $binary.FullName -LocalAddress $localAddress -RemoteAddress $rule.Remote `
                -EdgeTraversalPolicy Block -Protocol $rule.Protocol -LocalPort $rule.LocalPort
        } else {
            New-NetFirewallRule -PolicyStore PersistentStore -Name $rule.Name -DisplayName $rule.Name `
                -Group $group -Direction Inbound -Action Allow -Enabled True -Profile Private `
                -Program $binary.FullName -LocalAddress $localAddress -RemoteAddress $rule.Remote -EdgeTraversalPolicy Block `
                -Protocol $rule.Protocol -LocalPort $rule.LocalPort | Out-Null
            $added += $rule.Name
        }
    }
} catch {
    foreach ($name in $added) {
        Remove-NetFirewallRule -PolicyStore PersistentStore -Name $name -ErrorAction SilentlyContinue
    }
    throw
}

Remove-WhatsSIPFirewallRules $legacyGroup
