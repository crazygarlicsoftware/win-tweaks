<# :
@echo off
rem Double-click to run. Asks for admin rights (UAC), then runs the PowerShell part below.
setlocal
set "HARDEN_SELF=%~f0"
fltmc >nul 2>&1 || (
    echo Requesting administrator rights...
    powershell -NoProfile -Command "Start-Process -FilePath $env:HARDEN_SELF -Verb RunAs" || pause
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ([IO.File]::ReadAllText($env:HARDEN_SELF))"
if errorlevel 1 pause
exit /b
#>

# ---------------------------------------------------------------------------
# Windows Firewall hardening
#  - Blocks every inbound TCP/UDP port except the services you open here
#    (plus DHCP replies on UDP 68/546 so the PC keeps its IP address).
#  - Each open service is allowed only from the addresses you enter; a matching
#    Block rule stops every other source (Block beats Allow in Windows Firewall,
#    so built-in Windows allow rules cannot reopen anything).
#  - All rules are named "Hardening - ..." and can be seen in wf.msc.
# ---------------------------------------------------------------------------

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Numerics
$BigInt = [System.Numerics.BigInteger]

$Prefix         = 'Hardening - '
$GroupName      = 'Hardening'
$TailscaleCidrs = @('100.64.0.0/10', 'fd7a:115c:a1e0::/48')
$AlwaysOpenUdp  = @(68, 546)
$BuiltIns = @(
    [pscustomobject]@{ Name = 'RDP';       Label = 'Remote Desktop (RDP)'; Protocols = @('TCP', 'UDP'); Port = '3389'  }
    [pscustomobject]@{ Name = 'SSH';       Label = 'SSH';                  Protocols = @('TCP');        Port = '22'    }
    [pscustomobject]@{ Name = 'Tailscale'; Label = 'Tailscale';            Protocols = @('UDP');        Port = '41641' }
)

# ---------- address math ----------

function ConvertTo-BigInt([Net.IPAddress]$Ip) {
    $b = $Ip.GetAddressBytes()
    [Array]::Reverse($b)
    $BigInt::new([byte[]]($b + [byte]0))
}

function ConvertFrom-BigInt($N, [bool]$V6) {
    $len = if ($V6) { 16 } else { 4 }
    $src = $N.ToByteArray()
    $out = New-Object byte[] $len
    for ($i = 0; $i -lt [Math]::Min($len, $src.Length); $i++) { $out[$i] = $src[$i] }
    [Array]::Reverse($out)
    ([Net.IPAddress]::new($out)).ToString()
}

function ConvertTo-IpAddress([string]$Text) {
    $t = $Text.Trim()
    if ($t -notmatch ':' -and $t -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { throw "'$t' is not an IP address" }
    $ip = $null
    if (-not [Net.IPAddress]::TryParse($t, [ref]$ip)) { throw "'$t' is not an IP address" }
    $ip
}

# Accepts 1.2.3.4, 1.2.3.0/24, 1.2.3.0/255.255.255.0, 1.2.3.4-1.2.3.9, IPv6 equivalents.
function Get-IpRange([string]$Text) {
    $t = $Text.Trim()
    if ($t -match '^([0-9a-fA-F:.]+)-([0-9a-fA-F:.]+)$') {
        $a = ConvertTo-IpAddress $Matches[1]; $b = ConvertTo-IpAddress $Matches[2]
        if ($a.AddressFamily -ne $b.AddressFamily) { throw "'$t' mixes IPv4 and IPv6" }
        $s = ConvertTo-BigInt $a; $e = ConvertTo-BigInt $b
        if ($s -gt $e) { throw "'$t' range is backwards" }
        return [pscustomobject]@{ V6 = ($a.AddressFamily -eq 'InterNetworkV6'); Start = $s; End = $e; Text = "$a-$b" }
    }
    $addr = $t; $len = $null
    if ($t -match '^(.+)/(.+)$') {
        $addr = $Matches[1]; $m = $Matches[2]
        if ($m -match '^\d{1,3}$') { $len = [int]$m }
        else {
            $len = 0
            foreach ($byte in (ConvertTo-IpAddress $m).GetAddressBytes()) { $len += ([Convert]::ToString($byte, 2) -replace '0', '').Length }
        }
    }
    $ip   = ConvertTo-IpAddress $addr
    $v6   = $ip.AddressFamily -eq 'InterNetworkV6'
    $bits = if ($v6) { 128 } else { 32 }
    if ($null -eq $len) { $len = $bits }
    if ($len -lt 0 -or $len -gt $bits) { throw "'$t' has a bad prefix length" }
    $size  = $BigInt::Pow(2, $bits - $len)
    $n     = ConvertTo-BigInt $ip
    $start = $n - ($n % $size)
    $end   = $start + $size - $BigInt::One
    $txt   = if ($len -eq $bits) { $ip.ToString() } else { "$(ConvertFrom-BigInt $start $v6)/$len" }
    [pscustomobject]@{ V6 = $v6; Start = $start; End = $end; Text = $txt }
}

# Every address NOT covered by $Ranges, as firewall "a-b" ranges (IPv4 and IPv6).
function Get-ComplementRanges($Ranges) {
    $result = @()
    foreach ($v6 in $false, $true) {
        $bits = if ($v6) { 128 } else { 32 }
        $max  = $BigInt::Pow(2, $bits) - $BigInt::One
        $next = $BigInt::Zero
        foreach ($r in @($Ranges | Where-Object { $_.V6 -eq $v6 } | Sort-Object Start)) {
            if ($r.Start -gt $next) {
                $a = ConvertFrom-BigInt $next $v6; $b = ConvertFrom-BigInt ($r.Start - $BigInt::One) $v6
                $result += if ($a -eq $b) { $a } else { "$a-$b" }
            }
            $after = $r.End + $BigInt::One
            if ($after -gt $next) { $next = $after }
        }
        if ($next -le $max) {
            $a = ConvertFrom-BigInt $next $v6; $b = ConvertFrom-BigInt $max $v6
            $result += if ($a -eq $b) { $a } else { "$a-$b" }
        }
    }
    $result
}

# ---------- port math ----------

function ConvertTo-PortRange([string]$Text) {
    if ($Text -notmatch '^(\d{1,5})(?:-(\d{1,5}))?$') { return $null }
    $s = [int]$Matches[1]
    $e = if ($Matches[2]) { [int]$Matches[2] } else { $s }
    if ($s -lt 1 -or $e -gt 65535 -or $s -gt $e) { return $null }
    [pscustomobject]@{ S = $s; E = $e }
}

function Get-PortComplement($Open) {
    $result = @(); $next = 1
    foreach ($r in @($Open | Sort-Object S)) {
        if ($r.S -gt $next) { $result += if ($next -eq $r.S - 1) { "$next" } else { "$next-$($r.S - 1)" } }
        if ($r.E + 1 -gt $next) { $next = $r.E + 1 }
    }
    if ($next -le 65535) { $result += if ($next -eq 65535) { '65535' } else { "$next-65535" } }
    $result
}

# ---------- firewall rules ----------

function Get-HardenedRules {
    $pattern = '^' + [regex]::Escape($Prefix) + '(.+) \((TCP|UDP)-In\)$'
    foreach ($r in @(Get-NetFirewallRule -DisplayName "$Prefix*" -ErrorAction SilentlyContinue)) {
        if ($r.Direction -ne 'Inbound' -or $r.Action -ne 'Allow') { continue }
        if ($r.DisplayName -notmatch $pattern) { continue }
        $name = $Matches[1]; $proto = $Matches[2]
        $ports  = @(($r | Get-NetFirewallPortFilter).LocalPort)
        $remote = @(($r | Get-NetFirewallAddressFilter).RemoteAddress | ForEach-Object {
            $addr = $_
            if ($addr -eq 'Any') { 'Any' } else { try { (Get-IpRange $addr).Text } catch { $addr } }
        })
        [pscustomobject]@{ Name = $name; Proto = $proto; Ports = $ports; Remote = $remote }
    }
}

function Get-ServiceSummary {
    @(Get-HardenedRules) | Group-Object Name | ForEach-Object {
        $first  = $_.Group[0]
        $protos = @($_.Group.Proto | Sort-Object -Unique)
        [pscustomobject]@{
            Name        = $_.Name
            Protocol    = $protos -join '+'
            Port        = $first.Ports -join ','
            AllowedFrom = $first.Remote -join ', '
            Remote      = $first.Remote
        }
    }
}

function Get-ServiceRules([string]$Name) {
    @(Get-NetFirewallRule -DisplayName "$Prefix$Name (*-In)", "${Prefix}Block $Name other sources (*-In)" -ErrorAction SilentlyContinue)
}

function Find-PortConflict([string]$Name, [string[]]$Protocols, [string]$Port) {
    $new = ConvertTo-PortRange $Port
    foreach ($e in @(Get-HardenedRules)) {
        if ($e.Name -eq $Name -or $Protocols -notcontains $e.Proto) { continue }
        foreach ($ep in $e.Ports) {
            $r = ConvertTo-PortRange $ep
            if ($r -and $r.S -le $new.E -and $new.S -le $r.E) { return "$($e.Name) ($($e.Proto) $ep)" }
        }
    }
    $null
}

function Set-HardenedService([string]$Name, [string[]]$Protocols, [string]$Port, [string[]]$Remote) {
    $old = Get-ServiceRules $Name
    $block = @()
    if ($Remote -notcontains 'Any') { $block = @(Get-ComplementRanges @($Remote | ForEach-Object { Get-IpRange $_ })) }
    foreach ($proto in $Protocols) {
        New-NetFirewallRule -DisplayName "$Prefix$Name ($proto-In)" -Group $GroupName -Direction Inbound -Action Allow `
            -Protocol $proto -LocalPort $Port -RemoteAddress $Remote -Profile Any | Out-Null
        if ($block.Count) {
            New-NetFirewallRule -DisplayName "${Prefix}Block $Name other sources ($proto-In)" -Group $GroupName -Direction Inbound -Action Block `
                -Protocol $proto -LocalPort $Port -RemoteAddress $block -Profile Any | Out-Null
        }
    }
    $old | Remove-NetFirewallRule
}

function Remove-HardenedService([string]$Name) {
    Get-ServiceRules $Name | Remove-NetFirewallRule
}

# Recreates the two "Block all" rules so that only the open services' ports (and DHCP) are left unblocked.
function Update-BlanketBlock {
    Set-NetFirewallProfile -All -Enabled True -DefaultInboundAction Block -DefaultOutboundAction Allow
    $rules = @(Get-HardenedRules)
    foreach ($proto in 'TCP', 'UDP') {
        $open = @()
        foreach ($r in @($rules | Where-Object Proto -eq $proto)) {
            foreach ($p in $r.Ports) { $pr = ConvertTo-PortRange $p; if ($pr) { $open += $pr } }
        }
        if ($proto -eq 'UDP') { foreach ($p in $AlwaysOpenUdp) { $open += [pscustomobject]@{ S = $p; E = $p } } }
        $blocked = @(Get-PortComplement $open)
        $name = "${Prefix}Block all ($proto-In)"
        $old = @(Get-NetFirewallRule -DisplayName $name -ErrorAction SilentlyContinue)
        if ($blocked.Count) {
            New-NetFirewallRule -DisplayName $name -Group $GroupName -Direction Inbound -Action Block `
                -Protocol $proto -LocalPort $blocked -Profile Any | Out-Null
        }
        $old | Remove-NetFirewallRule
    }
}

# ---------- prompts ----------

function Read-YesNo([string]$Prompt, $Default = $null) {
    $hint = if ($Default -eq $true) { '[Y/n]' } elseif ($Default -eq $false) { '[y/N]' } else { '(y/n)' }
    while ($true) {
        $a = "$(Read-Host "$Prompt $hint")".Trim().ToLower()
        if ($a -eq '' -and $null -ne $Default) { return [bool]$Default }
        if ($a -in 'y', 'yes') { return $true }
        if ($a -in 'n', 'no')  { return $false }
    }
}

function Read-Cidrs([string]$Prompt, [string[]]$Default) {
    while ($true) {
        $d = @($Default | Where-Object { $_ }) -join ', '
        $q = if ($d) { "$Prompt [$d]" } else { $Prompt }
        $in = "$(Read-Host $q)".Trim()
        if (-not $in) { $in = $d }
        $tokens = @($in -split '[,\s]+' | Where-Object { $_ })
        if (-not $tokens.Count) { continue }
        try {
            $out = @()
            foreach ($t in $tokens) {
                if ($t -eq 'any') { return , @('Any') }
                if ($t -eq 'tailscale') { $out += $TailscaleCidrs; continue }
                $r = Get-IpRange $t
                if ($t -match '/' -and $r.Text -ne $t) { Write-Host "    note: $t -> $($r.Text)" -ForegroundColor DarkGray }
                $out += $r.Text
            }
            return , @($out | Select-Object -Unique)
        } catch {
            Write-Host "    $($_.Exception.Message). Try again." -ForegroundColor Yellow
        }
    }
}

function Get-LocalSubnet {
    try {
        $cfg = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
        $a = @($cfg.IPv4Address)[0]
        (Get-IpRange "$($a.IPAddress)/$($a.PrefixLength)").Text
    } catch { $null }
}

function Test-InRdpSession { $env:SESSIONNAME -like 'RDP-*' }

function Write-AddressHelp {
    Write-Host 'Addresses: comma-separated CIDRs or IPs, e.g. 192.168.1.0/24, 192.168.1.50' -ForegroundColor DarkGray
    Write-Host "Keywords : 'any' = from anywhere, 'tailscale' = your Tailscale network. Enter keeps [default]." -ForegroundColor DarkGray
}

# ---------- menu actions ----------

function Show-Status {
    Write-Host ''
    foreach ($c in @(Get-NetConnectionProfile)) {
        Write-Host ("Network '{0}' on {1}: {2} profile" -f $c.Name, $c.InterfaceAlias, $c.NetworkCategory)
    }
    foreach ($p in @(Get-NetFirewallProfile)) {
        Write-Host ("  {0,-8} firewall on: {1,-5} default inbound: {2}" -f $p.Name, $p.Enabled, $p.DefaultInboundAction)
    }
    $blanket = @(Get-NetFirewallRule -DisplayName "${Prefix}Block all (*-In)" -ErrorAction SilentlyContinue)
    if ($blanket.Count -lt 2) {
        Write-Host 'Blanket block: NOT applied yet (run option 1 or 2).' -ForegroundColor Yellow
    } else {
        Write-Host 'Blanket block: ON - every inbound TCP/UDP port not listed below is blocked (DHCP UDP 68/546 excepted).'
    }
    $svc = @(Get-ServiceSummary)
    if ($svc.Count) {
        Write-Host ''
        Write-Host 'Open services:' -ForegroundColor Cyan
        $svc | Format-Table Name, Protocol, Port, AllowedFrom -AutoSize -Wrap | Out-String | Write-Host
    } else {
        Write-Host 'Open services: none'
    }
}

function Invoke-BuiltInSetup {
    $current = @{}
    foreach ($s in @(Get-ServiceSummary)) { $current[$s.Name] = $s }
    $local = Get-LocalSubnet
    $plan = @()
    Write-Host ''
    Write-AddressHelp
    foreach ($b in $BuiltIns) {
        $cur = $current[$b.Name]
        $state = if ($cur) { "now open to: $($cur.AllowedFrom)" } else { 'now closed' }
        Write-Host ''
        if (-not (Read-YesNo "Do you use $($b.Label)? ($state)" ([bool]$cur))) {
            $plan += [pscustomobject]@{ Svc = $b; Open = $false; Remote = $null }
            continue
        }
        $conflict = Find-PortConflict $b.Name $b.Protocols $b.Port
        if ($conflict) {
            Write-Host "  Port $($b.Port) is already used by '$conflict'. Remove it first (option 3). Leaving $($b.Name) as is." -ForegroundColor Yellow
            continue
        }
        if ($cur) { $def = $cur.Remote }
        elseif ($b.Name -eq 'Tailscale') { $def = @('Any') }
        else { $def = @($local) }
        if ($b.Name -eq 'Tailscale') { Write-Host "  Tailscale peers connect from their public internet IPs, so 'any' is normal here." -ForegroundColor DarkGray }
        $remote = Read-Cidrs "  Allow $($b.Name) from" $def
        $plan += [pscustomobject]@{ Svc = $b; Open = $true; Remote = $remote }
    }
    if (-not $plan.Count) { return }

    Write-Host ''
    Write-Host 'Summary:' -ForegroundColor Cyan
    foreach ($p in $plan) {
        $desc = "$($p.Svc.Protocols -join '+') $($p.Svc.Port)"
        if ($p.Open) { Write-Host ("  OPEN   {0,-10} {1,-14} from {2}" -f $p.Svc.Name, $desc, ($p.Remote -join ', ')) }
        else         { Write-Host ("  CLOSE  {0,-10} {1}" -f $p.Svc.Name, $desc) }
    }
    Write-Host '  Every other inbound TCP/UDP port stays blocked (except services added with option 2).'
    if (Test-InRdpSession) { Write-Host '  WARNING: you are connected over Remote Desktop. If your address is not allowed, you will be cut off.' -ForegroundColor Yellow }
    if (-not (Read-YesNo 'Apply these changes?')) { Write-Host 'Nothing changed.'; return }

    foreach ($p in $plan) {
        if ($p.Open) { Set-HardenedService $p.Svc.Name $p.Svc.Protocols $p.Svc.Port $p.Remote }
        else         { Remove-HardenedService $p.Svc.Name }
    }
    Update-BlanketBlock
    Write-Host 'Done.' -ForegroundColor Green
    Show-Status
}

function Invoke-AddPort {
    Write-Host ''
    while ($true) {
        $name = "$(Read-Host 'Service name (e.g. Web Server)')".Trim()
        if ($name -match '^[A-Za-z0-9][A-Za-z0-9 _.-]{0,39}$' -and $name -notmatch '^Block\b') { break }
        Write-Host '  Use letters, numbers, spaces, - _ . (max 40 chars), not starting with "Block".' -ForegroundColor Yellow
    }
    if (@(Get-HardenedRules | Where-Object Name -eq $name).Count) {
        if (-not (Read-YesNo "  '$name' already exists. Replace it?")) { return }
    }
    while ($true) {
        $port = ("$(Read-Host 'Port or range (e.g. 8080 or 5000-5010)')" -replace '\s', '')
        if (ConvertTo-PortRange $port) { break }
        Write-Host '  Enter a number 1-65535, or a range like 5000-5010.' -ForegroundColor Yellow
    }
    while ($true) {
        $p = "$(Read-Host 'Protocol: TCP, UDP or Both')".Trim().ToUpper()
        if ($p -in 'TCP', 'UDP', 'BOTH') { break }
    }
    $protocols = if ($p -eq 'BOTH') { @('TCP', 'UDP') } else { @($p) }
    $conflict = Find-PortConflict $name $protocols $port
    if ($conflict) { Write-Host "  That port is already used by '$conflict'. Remove it first (option 3)." -ForegroundColor Red; return }

    Write-AddressHelp
    $remote = Read-Cidrs 'Allow from' @(Get-LocalSubnet)

    Write-Host ''
    Write-Host 'Summary:' -ForegroundColor Cyan
    Write-Host ("  OPEN   {0}  {1} {2}  from {3}" -f $name, ($protocols -join '+'), $port, ($remote -join ', '))
    Write-Host '  Every other inbound TCP/UDP port stays blocked.'
    if (-not (Read-YesNo 'Apply?')) { Write-Host 'Nothing changed.'; return }
    Set-HardenedService $name $protocols $port $remote
    Update-BlanketBlock
    Write-Host 'Done.' -ForegroundColor Green
    Show-Status
}

function Invoke-RemoveService {
    $svc = @(Get-ServiceSummary)
    if (-not $svc.Count) { Write-Host 'No services are open.'; return }
    Write-Host ''
    for ($i = 0; $i -lt $svc.Count; $i++) {
        Write-Host ("  {0}) {1}  {2} {3}  from {4}" -f ($i + 1), $svc[$i].Name, $svc[$i].Protocol, $svc[$i].Port, $svc[$i].AllowedFrom)
    }
    $sel = "$(Read-Host 'Number to close (Enter to cancel)')".Trim()
    if (-not $sel) { return }
    $n = 0
    if (-not [int]::TryParse($sel, [ref]$n) -or $n -lt 1 -or $n -gt $svc.Count) { Write-Host 'Invalid choice.'; return }
    $s = $svc[$n - 1]
    if ($s.Name -eq 'RDP' -and (Test-InRdpSession)) { Write-Host 'WARNING: you are connected over Remote Desktop; closing RDP will cut you off.' -ForegroundColor Yellow }
    if (-not (Read-YesNo "Close '$($s.Name)' ($($s.Protocol) $($s.Port))?")) { return }
    Remove-HardenedService $s.Name
    Update-BlanketBlock
    Write-Host 'Done.' -ForegroundColor Green
    Show-Status
}

function Main {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host 'This needs administrator rights. Double-click the file and accept the UAC prompt.' -ForegroundColor Red
        exit 1
    }
    Show-Status
    while ($true) {
        Write-Host ''
        Write-Host '=== Firewall Hardening ===' -ForegroundColor Cyan
        Write-Host ' 1) Set up RDP / SSH / Tailscale'
        Write-Host ' 2) Open a port for another service'
        Write-Host ' 3) Close (remove) a service'
        Write-Host ' 4) Show current rules'
        Write-Host ' Q) Quit'
        $choice = "$(Read-Host 'Choose')".Trim()
        try {
            switch ($choice) {
                '1' { Invoke-BuiltInSetup }
                '2' { Invoke-AddPort }
                '3' { Invoke-RemoveService }
                '4' { Show-Status }
                'q' { return }
                default { Write-Host 'Pick 1-4 or Q.' }
            }
        } catch {
            Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}

if (-not $env:HARDEN_NO_MAIN) {
    try { Main; exit 0 } catch { Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
}
