# Everything below is PowerShell. It works with the version built in to Windows.
$ErrorActionPreference = 'Stop'

# ---- Install / uninstall (for this user only, no admin rights needed) ----
$Marker = 'Check WiFi - is this network safe to use?'

function Add-PathEntry([string]$Path, [string]$Entry) {
    $parts = @($Path.Split(';') | Where-Object { $_ })
    if ($parts -contains $Entry) { return $Path }
    return (($parts + $Entry) -join ';')
}
function Remove-PathEntry([string]$Path, [string]$Entry) {
    return (@($Path.Split(';') | Where-Object { $_ -and $_ -ne $Entry }) -join ';')
}
function Update-UserPath([string]$Entry, [bool]$Add) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        # Read it unexpanded, so entries such as %USERPROFILE%\bin survive
        $old = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if ($Add) { $new = Add-PathEntry $old $Entry } else { $new = Remove-PathEntry $old $Entry }
        if ($new -ne $old) {
            $key.SetValue('Path', $new, [Microsoft.Win32.RegistryValueKind]::ExpandString)
            # Setting any variable this way tells Windows to reload them
            [Environment]::SetEnvironmentVariable('WIFICHECK_REFRESH', '1', 'User')
            [Environment]::SetEnvironmentVariable('WIFICHECK_REFRESH', $null, 'User')
        }
    } finally { $key.Close() }
}
function Get-ShortcutPaths {
    foreach ($place in 'Desktop', 'Programs') {
        $folder = [Environment]::GetFolderPath($place)
        if ($folder) { Join-Path $folder 'WiFi Check.lnk' }
    }
}

# ---- Built-in Windows parts the check needs. Returns what is missing or blocked ----
function Get-MissingParts {
    if ($PSVersionTable.PSVersion.Major -lt 5) { "PowerShell 5 or newer (this is $($PSVersionTable.PSVersion))" }
    foreach ($name in 'Get-Random', 'Get-ItemProperty', 'Select-Object', 'Select-String', 'Sort-Object', 'Where-Object') {
        if (-not (Get-Command $name -ErrorAction SilentlyContinue)) { "PowerShell command $name" }
    }
    try {
        $socket = New-Object Net.Sockets.Socket([Net.Sockets.AddressFamily]::InterNetwork,
            [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp)
        $socket.Close()
    } catch { 'Network access from PowerShell' }
    try { [void][Security.Authentication.SslProtocols]::Tls12 } catch { 'TLS 1.2 support' }
}
function Show-MissingParts($Parts) {
    Write-Host ''
    Write-Host 'Something that normally comes with Windows is missing or blocked.'
    Write-Host "WiFi Check can't work until that's fixed."
    Write-Host ''
    Write-Host 'Please send this message to IT:'
    Write-Host '  WiFi Check needs these on my computer:'
    foreach ($part in $Parts) { Write-Host "    - $part" }
}

$InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\WiFiCheck'
$Target = Join-Path $InstallDir 'wificheck.cmd'
$FirstArg = ([string]$env:WIFICHECK_DNS).Trim()

$StateDir = Join-Path $env:LOCALAPPDATA 'WiFiCheck'
$StateFile = Join-Path $StateDir 'networks.txt'   # one line per router: hardware address, tab, DNS servers
function Clear-Networks {
    if (Test-Path -LiteralPath $StateFile) { Remove-Item -LiteralPath $StateFile }
    if ((Test-Path -LiteralPath $StateDir) -and -not (Get-ChildItem -LiteralPath $StateDir -Force)) { Remove-Item -LiteralPath $StateDir }
}

if ($FirstArg -eq '--forget') {
    Clear-Networks
    Write-Host 'Done. WiFi Check has forgotten the networks it remembered.'
    exit 0
}
if ($FirstArg -eq '--version') { Write-Host 'wificheck @VERSION@'; exit 0 }
if ($FirstArg.StartsWith('-') -and $FirstArg -notin '--install', '--uninstall', '--home') {
    Write-Host 'wificheck              check the network you are on'
    Write-Host 'wificheck --home       look closer at a network you own (router and devices)'
    Write-Host 'wificheck --forget     forget the networks it remembers'
    Write-Host 'wificheck --install    install it for this user'
    Write-Host 'wificheck --uninstall  remove WiFi Check'
    Write-Host 'wificheck --version    show the version'
    exit 0
}

if ($FirstArg -eq '--uninstall') {
    $problems = @()
    try { Clear-Networks } catch { $problems += $StateFile }
    try { Update-UserPath $InstallDir $false } catch { $problems += 'the wificheck command (PATH)' }
    foreach ($link in Get-ShortcutPaths) {
        try { if (Test-Path -LiteralPath $link) { Remove-Item -LiteralPath $link } } catch { $problems += $link }
    }
    try {
        if (Test-Path -LiteralPath $Target) { Remove-Item -LiteralPath $Target }
        if ((Test-Path -LiteralPath $InstallDir) -and -not (Get-ChildItem -LiteralPath $InstallDir -Force)) { Remove-Item -LiteralPath $InstallDir }
    } catch { $problems += $Target }
    Write-Host ''
    if ($problems.Count) { Write-Host ('Could not remove: ' + ($problems -join ', ')); exit 1 }
    Write-Host 'WiFi Check was removed.'
    exit 0
}

if ($FirstArg -eq '--install' -or [IO.Path]::GetFileName($env:WIFICHECK_FILE) -like 'Install*') {
    Write-Host ''
    Write-Host 'Installing WiFi Check...'
    # Check first, so nothing is installed if it couldn't work
    $missing = @(Get-MissingParts)
    if ($missing.Count) {
        Show-MissingParts $missing
        Write-Host ''
        Write-Host 'WiFi Check was not installed.'
        exit 1
    }
    try {
        if ((Test-Path -LiteralPath $Target) -and -not [IO.File]::ReadAllText($Target).Contains($Marker)) {
            throw "A different file already exists at $Target"
        }
        [void][IO.Directory]::CreateDirectory($InstallDir)
        [IO.File]::WriteAllText($Target, [IO.File]::ReadAllText($env:WIFICHECK_FILE))
    } catch {
        Write-Host ('Not installed: ' + $_.Exception.Message)
        exit 1
    }
    $icon = $true
    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($link in Get-ShortcutPaths) {
            $shortcut = $shell.CreateShortcut($link)
            $shortcut.TargetPath = $Target
            $shortcut.Description = 'Check whether this Wi-Fi is safe to use'
            $shortcut.Save()
        }
    } catch { $icon = $false }
    $command = $true
    try { Update-UserPath $InstallDir $true } catch { $command = $false }
    Write-Host ''
    Write-Host 'Installed. To check a Wi-Fi:'
    if ($icon) { Write-Host '  - double-click "WiFi Check" on your desktop' }
    if ($command) { Write-Host '  - or open a NEW terminal window and type: wificheck' }
    if (-not $icon) { Write-Host 'The desktop icon could not be created.' }
    if (-not $command) { Write-Host 'The wificheck command could not be set up.' }
    if (-not $icon -and -not $command) { Write-Host "Open this file instead: $Target" }
    Write-Host ''
    Write-Host 'To remove it later, type: wificheck --uninstall'
    if ($icon -and $command) { exit 0 } else { exit 1 }
}


$KnownBad = @('83.141.73.50', '77.73.131.151', '147.45.69.3')
$Sites = @('aadcdn.msftauth.net', 'login.microsoftonline.com', 'accounts.google.com',
           'www.google.com', 'www.apple.com', 'github.com', 'www.paypal.com', 'www.facebook.com')
$HttpSites = @('github.com', 'www.paypal.com', 'www.facebook.com', 'login.microsoftonline.com')
$Tries = 3   # some bad servers only lie part of the time

$Report = @{ Level = 0; Finished = $true; Checks = @(); Facts = @(); Notes = @(); Tip = ''; Issuers = @{} }

# The older Windows console has no check mark in its font, so only Windows Terminal gets one
$Symbols = $env:WT_SESSION -and -not [Console]::IsOutputRedirected
if ($Symbols) { $Marks = @{ ok = [string][char]0x2713; caution = '!'; danger = [string][char]0x2717; info = '-' } }
else { $Marks = @{ ok = '[OK]'; caution = '[!] '; danger = '[X] '; info = '[-] ' } }
$Colors = @{ ok = 'Green'; caution = 'Yellow'; danger = 'Red'; info = 'DarkGray' }

function Add-Check([string]$Status, [string]$Label, [string]$Text) {
    # Several servers or sites can fail the same check. One row is enough, and the facts list each one
    if (@($Report.Checks | Where-Object { $_.Label -eq $Label -and $_.Text -eq $Text }).Count) { return }
    $Report.Checks += @{ Status = $Status; Label = $Label; Text = $Text }
}
function Add-Fact([string]$Label, [string]$Text) { $Report.Facts += @{ Label = $Label; Text = $Text } }
function Add-Caution([string]$Label, [string]$Text, [string]$Note) {
    if ($Report.Level -lt 1) { $Report.Level = 1 }
    Add-Check 'caution' $Label $Text
    if ($Report.Notes -notcontains $Note) { $Report.Notes += $Note }
}
function Add-Danger([string]$Label, [string]$Text) {
    $Report.Level = 2
    Add-Check 'danger' $Label $Text
}

function Test-PrivateAddress([string]$Ip) {
    $b = ([Net.IPAddress]::Parse($Ip)).GetAddressBytes()
    return ($b[0] -in 0, 10, 127, 255) -or
           ($b[0] -eq 169 -and $b[1] -eq 254) -or
           ($b[0] -eq 192 -and $b[1] -eq 168) -or
           ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or
           ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) -or
           ($b[0] -eq 198 -and $b[1] -in 18, 19)
}

# Ask one DNS server directly. Returns @{ Replied; Ips }
function Invoke-DnsQuery([string]$Server, [string]$Name) {
    $answer = @{ Replied = $false; Ips = @() }
    $socket = $null
    try {
        $address = [Net.IPAddress]::Parse($Server)
        $id1 = Get-Random -Minimum 0 -Maximum 256
        $id2 = Get-Random -Minimum 0 -Maximum 256
        $packet = New-Object 'System.Collections.Generic.List[byte]'
        foreach ($x in @($id1, $id2, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0)) { $packet.Add([byte]$x) }
        foreach ($label in $Name.Split('.')) {
            $packet.Add([byte]$label.Length)
            foreach ($c in [Text.Encoding]::ASCII.GetBytes($label)) { $packet.Add($c) }
        }
        foreach ($x in @(0, 0, 1, 0, 1)) { $packet.Add([byte]$x) }

        $socket = New-Object Net.Sockets.Socket($address.AddressFamily,
            [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp)
        $socket.ReceiveTimeout = 2000
        $socket.Connect((New-Object Net.IPEndPoint($address, 53)))
        [void]$socket.Send($packet.ToArray())
        $reply = New-Object byte[] 4096
        $size = $socket.Receive($reply)
        if ($size -lt 12 -or $reply[0] -ne $id1 -or $reply[1] -ne $id2) { return $answer }
        $answer.Replied = $true

        $answerCount = [int]$reply[6] * 256 + [int]$reply[7]
        $pos = $packet.Count
        for ($i = 0; $i -lt $answerCount -and $pos -lt $size; $i++) {
            while ($reply[$pos] -ne 0 -and $reply[$pos] -lt 192) { $pos += [int]$reply[$pos] + 1 }
            if ($reply[$pos] -ge 192) { $pos += 2 } else { $pos += 1 }
            $type = [int]$reply[$pos] * 256 + [int]$reply[$pos + 1]
            $length = [int]$reply[$pos + 8] * 256 + [int]$reply[$pos + 9]
            $pos += 10
            if ($type -eq 1 -and $length -eq 4 -and ($pos + 4) -le $size) {
                $answer.Ips += ('{0}.{1}.{2}.{3}' -f $reply[$pos], $reply[$pos + 1], $reply[$pos + 2], $reply[$pos + 3])
            }
            $pos += $length
        }
    } catch {
        # No reply, or an unreadable one: keep the addresses read so far
    } finally {
        if ($socket) { $socket.Close() }
    }
    return $answer
}

# Is the real site at this address? Returns ok, badcert or noconnect
function Test-Certificate([string]$SiteName, [string]$Ip) {
    $client = $null
    $ssl = $null
    $state = @{ Seen = $false; Errors = $null; Issuer = '' }
    try {
        $client = New-Object Net.Sockets.TcpClient
        $wait = $client.BeginConnect($Ip, 443, $null, $null)
        if (-not $wait.AsyncWaitHandle.WaitOne(5000)) { return 'noconnect' }
        $client.EndConnect($wait)
        $client.ReceiveTimeout = 6000
        $client.SendTimeout = 6000
        # Record the certificate result, then close. Nothing is ever sent to the site.
        $callback = [Net.Security.RemoteCertificateValidationCallback] {
            param($sender, $certificate, $chain, $errors)
            $state.Seen = $true
            $state.Errors = $errors
            $state.Issuer = $certificate.Issuer
            return $true
        }
        $ssl = New-Object Net.Security.SslStream($client.GetStream(), $false, $callback)
        $ssl.AuthenticateAsClient($SiteName, $null, [Security.Authentication.SslProtocols]::Tls12, $false)
    } catch {
        # fall through: what the callback saw decides the result
    } finally {
        if ($ssl) { $ssl.Dispose() }
        if ($client) { $client.Close() }
    }
    if (-not $state.Seen) { return 'noconnect' }
    if ($state.Errors -eq [Net.Security.SslPolicyErrors]::None) {
        $issuer = $state.Issuer
        if ($issuer -match '(^|[,;]\s*)O=("[^"]+"|[^,;]+)') { $issuer = $Matches[2].Trim('"') }
        $Report.Issuers[$SiteName] = $issuer
        return 'ok'
    }
    return 'badcert'
}

# Returns @{ Code; Body }, with Code 0 if there was no reply
function Get-PlainPage([string]$Url) {
    $response = $null
    try {
        $request = [Net.HttpWebRequest][Net.WebRequest]::Create($Url)
        $request.AllowAutoRedirect = $false
        $request.UserAgent = 'Mozilla/5.0'
        $request.Proxy = $null
        $request.Timeout = 6000
        $request.ReadWriteTimeout = 6000
        $response = $request.GetResponse()
        $reader = New-Object IO.StreamReader($response.GetResponseStream())
        return @{ Code = [int]$response.StatusCode; Body = $reader.ReadToEnd(); Location = [string]$response.Headers['Location'] }
    } catch {
        $e = $_.Exception
        while ($e -and -not ($e -is [Net.WebException])) { $e = $e.InnerException }
        if ($e -and $e.Response) { return @{ Code = [int]$e.Response.StatusCode; Body = ''; Location = '' } }
        return @{ Code = 0; Body = ''; Location = '' }
    } finally {
        if ($response) { $response.Close() }
    }
}

function Get-DnsServers {
    $found = @()
    try {
        foreach ($nic in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback') { continue }
            $p = $nic.GetIPProperties()
            # Skip virtual adapters that don't lead to the internet
            $gateways = @($p.GatewayAddresses | Where-Object { $_.Address.ToString() -notin '0.0.0.0', '::' })
            if ($gateways.Count -eq 0 -and $nic.NetworkInterfaceType -ne 'Ppp') { continue }
            foreach ($d in $p.DnsAddresses) {
                $text = $d.ToString()
                # Windows lists fec0:... when no IPv6 DNS is set
                if (-not $text.StartsWith('fec0:')) { $found += $text }
            }
        }
    } catch { }   # an empty list ends in COULD NOT CHECK or "not checked"
    return $found
}

function Get-RouterAddresses {
    $found = @()
    try {
        foreach ($nic in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($nic.OperationalStatus -ne 'Up') { continue }
            foreach ($g in $nic.GetIPProperties().GatewayAddresses) {
                $text = $g.Address.ToString()
                if ($g.Address.AddressFamily -eq 'InterNetwork' -and $text -ne '0.0.0.0') { $found += $text }
            }
        }
    } catch { }
    return @($found | Select-Object -Unique)
}

# address -> hardware address, for devices this computer has talked to
function Get-Neighbours {
    $macs = @{}
    try {
        foreach ($line in (arp.exe -a)) {
            if ($line -match '^\s*(\d+\.\d+\.\d+\.\d+)\s+([0-9a-fA-F]{2}(-[0-9a-fA-F]{2}){5})\s') {
                $ip = $Matches[1]
                $mac = $Matches[2].ToLower()
                if ($mac -notmatch '^(ff-ff-ff-ff-ff-ff|01-00-5e-.*|00-00-00-00-00-00)$') { $macs[$ip] = $mac }
            }
        }
    } catch { }
    return $macs
}

# Is another device posing as the router? (ARP spoofing)
function Test-RouterIdentity($Routers, $Before, $After) {
    $note = 'Another device may be posing as the router and reading traffic. Use a phone hotspot for work or banking, and tell IT.'
    $checked = 0
    $problem = $false
    foreach ($router in $Routers) {
        $mac = $After[$router]
        if (-not $mac) { continue }
        $checked++
        $twins = @($After.Keys | Where-Object { $_ -ne $router -and $After[$_] -eq $mac } | Sort-Object)
        if ($twins.Count) {
            $problem = $true
            Add-Caution 'Router' 'shares its address with another device (some do)' $note
            Add-Fact 'Router' "$router ($mac), same address as $($twins -join ' ')"
        } elseif ($Before[$router] -and $Before[$router] -ne $mac) {
            $problem = $true
            Add-Caution 'Router' 'changed its address during the check' $note
            Add-Fact 'Router' "$router changed from $($Before[$router]) to $mac"
        }
    }
    if ($checked -eq 0) { Add-Check 'info' 'Router' "not checked, its address isn't visible" }
    elseif (-not $problem) { Add-Check 'ok' 'Router' 'no sign of a fake one' }
}

# ---- wificheck --home : a closer look at a network you own ----
function Test-Port([string]$Ip, [int]$Port) {   # connects only, and sends nothing
    $client = New-Object Net.Sockets.TcpClient
    try {
        $wait = $client.BeginConnect($Ip, $Port, $null, $null)
        if (-not $wait.AsyncWaitHandle.WaitOne(2000)) { return $false }
        $client.EndConnect($wait)
        return $true
    } catch { return $false } finally { $client.Close() }
}
function Invoke-HomeScan {
    Write-Host ''
    Write-Host 'Home network scan'
    Write-Host ''
    $router = @(Get-RouterAddresses | Where-Object { Test-PrivateAddress $_ }) | Select-Object -First 1
    if (-not $router) {
        Write-Host 'No home router was found. Connect to your own Wi-Fi, turn off any VPN,'
        Write-Host 'then try again.'
        return 3
    }
    Write-Host "This looks for risky features on the router ($router) and lists the devices"
    Write-Host 'on the network. Only do this on a network you own or look after. At an office,'
    Write-Host 'hotel or cafe it can break the rules or set off alarms.'
    Write-Host ''
    $answer = Read-Host 'Is this your own network? Type yes to continue'
    if ("$answer".Trim() -ne 'yes') {
        Write-Host ''
        Write-Host 'Stopped. Nothing was scanned.'
        return 3
    }

    Write-Host ''
    Write-Host 'Checking the router...'
    $risky = 0
    foreach ($feature in @(
        @(21, 'FTP file sharing', 'Turn it off unless you use it. It sends passwords unprotected.'),
        @(22, 'SSH remote control', 'Turn it off unless you set it up yourself.'),
        @(23, 'Telnet remote control', 'Turn it off. It sends passwords unprotected and is often attacked.'),
        @(2323, 'Telnet remote control', 'Turn it off. It sends passwords unprotected and is often attacked.'),
        @(7547, 'Provider remote management (TR-069)', "Some providers need this. Ask yours whether it's protected."))) {
        if (Test-Port $router $feature[0]) {
            $risky++
            Write-Row 'caution' "Port $($feature[0])" "$($feature[1]) is on"
            Write-Wrapped '    ' $feature[2]
        }
    }
    if ($risky -eq 0) { Write-Row 'ok' 'Router' 'none of the risky features it looks for are on' }

    Write-Host ''
    Write-Host 'Looking for devices, about 5 seconds...'
    $base = $router.Substring(0, $router.LastIndexOf('.'))
    $udp = New-Object Net.Sockets.UdpClient
    foreach ($i in 1..254) { try { [void]$udp.Send([byte[]]@(10), 1, "$base.$i", 9) } catch { } }
    $udp.Close()
    Start-Sleep -Seconds 4
    $macs = Get-Neighbours
    $devices = @($macs.Keys | Where-Object { $_.StartsWith("$base.") } | Sort-Object { [int]$_.Split('.')[3] })
    foreach ($ip in $devices) {
        $label = ''
        # The second hex digit shows a made-up "private" address, as phones use
        if ($macs[$ip] -match '^.[26ae]') { $label = 'private address, often a phone or laptop' }
        if ($ip -eq $router) { $label = 'your router' }
        Write-Host ('  {0,-16} {1,-18} {2}' -f $ip, $macs[$ip], $label)
    }
    Write-Host ''
    Write-Host "Devices found: $($devices.Count). This computer isn't listed. Sleeping devices may be missing."
    Write-Host ''
    Write-Host 'What to do:'
    if ($risky -gt 0) { Write-Host "  - Turn off the features listed above in the router's settings, or ask your provider." }
    Write-Host '  - Compare the list with your phones, computers, TVs and cameras.'
    Write-Host "  - If something isn't yours, change the Wi-Fi password and reconnect your devices."
    if ($risky -gt 0) { return 1 }
    return 0
}

function Show-Banner([string]$Text, [string]$Back, [string]$Fore, [string]$Status) {
    if ($Symbols -and $Status) { $Text = "$($Marks[$Status])  $Text" }
    Write-Host ''
    foreach ($line in '', "  $Text", '') {
        Write-Host $line.PadRight(56) -BackgroundColor $Back -ForegroundColor $Fore
    }
    Write-Host ''
}
function Write-Row([string]$Status, [string]$Label, [string]$Text) {
    Write-Host "  $($Marks[$Status])" -NoNewline -ForegroundColor $Colors[$Status]
    $row = ' {0,-17} {1}' -f $Label, $Text
    if ($Status -in 'caution', 'danger') { Write-Host $row -ForegroundColor $Colors[$Status] } else { Write-Host $row }
}
function Write-Wrapped([string]$Lead, [string]$Text) {
    $line = $Lead
    foreach ($word in $Text.Split(' ')) {
        if ($line.Length + $word.Length -gt 72) { Write-Host $line.TrimEnd(); $line = ' ' * $Lead.Length }
        $line += "$word "
    }
    Write-Host $line.TrimEnd()
}

function Invoke-Check {
    # ---- This computer's network settings ----
    $dns = @(Get-DnsServers)
    $ownDns = @($dns | ForEach-Object { $_.Split('%')[0] } | Sort-Object -Unique)
    if ($env:WIFICHECK_DNS) {
        foreach ($x in $env:WIFICHECK_DNS.Split(' ')) {
            $parsed = $null
            if ($x -and [Net.IPAddress]::TryParse($x, [ref]$parsed)) { $dns += $x }
        }
    }
    $dns = @($dns | Select-Object -Unique)

    $security = ''
    try {
        $match = netsh.exe wlan show interfaces 2>$null | Select-String '^\s*Authentication\s*:\s*(.+)$' | Select-Object -First 1
        if ($match) { $security = $match.Matches[0].Groups[1].Value.Trim() }
    } catch { }
    if (-not $security) { Add-Check 'info' 'Wi-Fi' 'security type not visible' }
    elseif ($security -match 'WEP') {
        Add-Caution 'Wi-Fi' "old, broken security ($security)" 'This Wi-Fi has weak protection. Use a phone hotspot for work or banking.'
    } elseif ($security -match '^(Open|None)$') {
        Add-Caution 'Wi-Fi' 'open, with no password' 'This is an open Wi-Fi, so people nearby may be able to listen in. Use a phone hotspot or the company VPN for work or banking.'
    } else { Add-Check 'ok' 'Wi-Fi' "encrypted ($security)" }
    # Nobody can detect silent listening, so say how exposed this Wi-Fi is to it
    if ($security -match 'Enterprise|802\.1X') { Add-Check 'info' 'Listening risk' 'low, each person has their own key' }
    elseif ($security -match 'WPA2|WPA-|^WPA$') { Add-Check 'info' 'Listening risk' 'medium, people with the password may capture traffic' }
    elseif ($security -match 'WPA3|OWE') { Add-Check 'info' 'Listening risk' 'low' }
    elseif ($security -match 'WEP|^(Open|None)$') { Add-Check 'info' 'Listening risk' 'high, anyone nearby may capture traffic' }

    try {
        $inet = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
        if ($inet.ProxyEnable -eq 1 -or $inet.AutoConfigURL) {
            Add-Caution 'Proxy' 'web traffic goes through one' "Your computer uses a proxy. That's fine if your company or VPN set it up. If you're not sure, ask IT."
        }
    } catch { }

    # ---- Login page, or no internet? ----
    $portal = 'offline'
    $google = Get-PlainPage 'http://connectivitycheck.gstatic.com/generate_204'
    if ($google.Code -eq 204) { $portal = 'open' }
    else {
        $apple = Get-PlainPage 'http://captive.apple.com/hotspot-detect.html'
        if ($apple.Body -match 'Success') { $portal = 'open' }
        elseif ($google.Code -ne 0 -or $apple.Code -ne 0) { $portal = 'login' }
    }

    $routers = @(Get-RouterAddresses)
    $before = Get-Neighbours   # compared again at the end

    # ---- Known-bad DNS servers ----
    foreach ($s in $dns) { if ($KnownBad -contains $s) { Add-Danger 'DNS server' 'known to be malicious'; Add-Fact 'Malicious DNS' $s } }
    Add-Fact 'DNS servers' ($dns -join ' ')

    # ---- Where does this network send well-known sites? ----
    $pairs = @{}
    foreach ($site in $Sites) {   # the way this computer's own programs do it
        try {
            foreach ($ip in [Net.Dns]::GetHostAddresses($site)) {
                if ($ip.AddressFamily -eq 'InterNetwork') { $pairs["$site $ip"] = $true }
            }
        } catch { }
    }
    $working = @()
    foreach ($s in $dns) {
        $alive = $false
        for ($n = 0; $n -lt 2 -and -not $alive; $n++) { $alive = (Invoke-DnsQuery $s 'www.google.com').Replied }
        if (-not $alive) { Add-Fact 'DNS server' "$s didn't answer directly"; continue }
        $working += $s
        $readable = 0
        foreach ($site in $Sites) {
            for ($n = 0; $n -lt $Tries; $n++) {
                foreach ($ip in (Invoke-DnsQuery $s $site).Ips) { $pairs["$site $ip"] = $true; $readable++ }
            }
        }
        if ($readable -eq 0) {
            $Report.Finished = $false
            Add-Fact 'DNS server' "$s gave no readable answers"
        }
    }

    # ---- Is the real site at that address? ----
    $good = 0
    $fake = 0
    $blocked = @()
    foreach ($pair in ($pairs.Keys | Sort-Object)) {
        $site, $ip = $pair.Split(' ')
        if ($KnownBad -contains $ip) {
            $fake++
            Add-Danger 'Websites' 'some lead to a fake server'
            Add-Fact 'Fake server' "$site -> $ip (known)"
        } elseif (Test-PrivateAddress $ip) {
            $blocked += $site
        } else {
            $status = Test-Certificate $site $ip
            if ($status -eq 'ok') { $good++ }
            elseif ($status -eq 'badcert' -and $portal -ne 'login') {
                $fake++
                Add-Danger 'Websites' "some lead to a server that isn't real"
                Add-Fact 'Bad certificate' "$site -> $ip"
            }
        }
    }
    if ($blocked.Count -gt 0) {
        Add-Fact 'Private address' (($blocked | Select-Object -Unique) -join ' ')
        Add-Caution 'Websites' 'some point to a private address' 'Some websites are blocked or redirected here. Ask IT before signing in to anything.'
    }
    if ($good -eq 0) {
        $Report.Finished = $false
        Add-Check 'info' 'Websites' 'none could be confirmed'
    } elseif ($fake -eq 0) {
        Add-Check 'ok' 'Websites' "lead to the real servers ($good addresses tested)"
    }

    # ---- Is something opening secure traffic with a certificate this computer trusts? ----
    # Unrelated companies use different issuers, so one issuer for all of them is odd
    if ($Report.Issuers.Count -ge 5) {
        $names = @($Report.Issuers.Values | Sort-Object -Unique)
        if ($names.Count -eq 1) {
            Add-Caution 'Secure traffic' "inspected by $($names[0])" "Something is opening your secure traffic. Some antivirus and work computers do this. If you're not sure, don't sign in to anything and ask IT."
        } else { Add-Check 'ok' 'Secure traffic' 'no sign of inspection' }
    }

    # ---- Does the network keep people on insecure pages? (HTTPS downgrade) ----
    if ($portal -eq 'open') {
        $secure = 0
        $down = @()
        foreach ($site in $HttpSites) {
            $page = Get-PlainPage "http://$site/"
            $redirect = $page.Code -ge 300 -and $page.Code -lt 400
            if ($redirect -and $page.Location -like 'https://*') { $secure++ }
            elseif (($page.Code -ge 200 -and $page.Code -lt 300) -or ($redirect -and $page.Location -like 'http://*')) { $down += $site }
        }
        if ($down.Count -ge 2) { Add-Danger 'Secure pages' 'several sites are kept on insecure pages' }
        elseif ($down.Count -eq 1) { Add-Caution 'Secure pages' 'one site stayed on an insecure page' 'A website may be blocked or altered here. Check for https:// in the address before you sign in.' }
        elseif ($secure -gt 0) { Add-Check 'ok' 'Secure pages' "sites switch to https ($secure tested)" }
        if ($down.Count) { Add-Fact 'Insecure pages' ($down -join ' ') }
    }

    # ---- This computer's own firewall (a tip, since it isn't about the network) ----
    try {
        $off = @(Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { "$($_.Enabled)" -eq 'False' })
        if ($off.Count) {
            Add-Fact 'Firewall' "off for $(($off | ForEach-Object { $_.Name }) -join ' ')"
            $Report.Tip = 'Windows firewall is off. Turn it on in Windows Security > Firewall & network protection, unless your antivirus has its own firewall.'
        } else { Add-Check 'ok' 'Firewall' 'on' }
    } catch { Add-Check 'info' 'Firewall' "couldn't confirm it's on" }

    # ---- Does DNS make up answers? ----
    if ($portal -ne 'login') {
        $madeUp = 'zz' + [Guid]::NewGuid().ToString('N').Substring(0, 20) + '.com'
        foreach ($s in $working) {
            for ($n = 0; $n -lt $Tries; $n++) {
                if ((Invoke-DnsQuery $s $madeUp).Ips.Count -gt 0) {
                    Add-Fact 'Made-up answers' "from DNS server $s"
                    Add-Caution 'DNS answers' "made up for sites that don't exist" 'This network changes some website lookups. Use a phone hotspot for work or banking.'
                    break
                }
            }
        }
    }
    $after = Get-Neighbours
    Test-RouterIdentity $routers $before $after
    if ($portal -ne 'open') { $Report.Finished = $false }

    # ---- Has this router's DNS changed since last time? ----
    $mac = $null
    foreach ($router in $routers) { if (-not $mac -and $after[$router]) { $mac = $after[$router] } }
    if ($mac -and $ownDns.Count) {
        try {
            $known = $null
            if (Test-Path -LiteralPath $StateFile) {
                foreach ($line in [IO.File]::ReadAllLines($StateFile)) {
                    $part = $line.Split("`t")
                    if ($null -eq $known -and $part.Count -eq 2 -and $part[0] -eq $mac) { $known = @($part[1].Split(' ')) }
                }
            }
            if ($known) {
                $added = @($ownDns | Where-Object { $known -notcontains $_ })
                if ($added.Count) {
                    Add-Fact 'New DNS' ($added -join ' ')
                    Add-Fact 'Previous DNS' ($known -join ' ')
                    Add-Caution 'DNS settings' 'changed since last time' "This Wi-Fi's settings changed since your last check. That's normal if you turned a VPN on or off, or someone updated the router. If nobody expected it, use a phone hotspot and tell IT. If it was expected, run: wificheck --forget"
                } else { Add-Check 'ok' 'DNS settings' 'same as last time' }
            } elseif ($Report.Level -lt 2 -and $Report.Finished) {
                [void][IO.Directory]::CreateDirectory($StateDir)
                [IO.File]::AppendAllText($StateFile, "$mac`t$($ownDns -join ' ')`r`n")
                Add-Check 'info' 'DNS settings' 'first visit, saved to compare next time'
            }
        } catch { Add-Check 'info' 'DNS settings' "couldn't compare with last time" }
    }
    return $portal
}

if ($FirstArg -eq '--home') { exit (Invoke-HomeScan) }

Write-Host ''
Write-Host 'Checking this network. This can take up to a minute...'
$missing = @(Get-MissingParts)
if ($missing.Count) {
    Show-Banner 'COULD NOT CHECK' 'Yellow' 'Black'
    Write-Host "Use your phone's hotspot for work or banking for now."
    Show-MissingParts $missing
    exit 3
}
$portal = 'offline'
try { $portal = Invoke-Check } catch {
    $Report.Finished = $false
    Add-Fact 'Error' $_.Exception.Message
}

if ($Report.Level -eq 2) {
    $rc = 2
    Show-Banner 'DO NOT USE THIS WI-FI' 'DarkRed' 'White' 'danger'
    Write-Host 'What to do' -ForegroundColor White
    Write-Host "  1. Disconnect now. Use your phone's hotspot instead."
    Write-Host "  2. Don't sign in to anything here."
    Write-Host '  3. Tell IT and send them a photo of this window.'
    Write-Host '  4. If you clicked past a security warning here, tell IT that too.'
} elseif (-not $Report.Finished) {
    $rc = 3
    Show-Banner 'COULD NOT CHECK' 'Yellow' 'Black'
    Write-Host 'What to do' -ForegroundColor White
    if ($portal -eq 'login') {
        Write-Host '  1. This Wi-Fi has a login page. Open your browser and finish it.'
        Write-Host "     Don't use your work or email password there."
        Write-Host '  2. Then run this check again.'
    } else {
        Write-Host "  1. Make sure you're connected, then run this check again."
        Write-Host "  2. If it still fails, use your phone's hotspot for work or banking."
    }
    foreach ($note in $Report.Notes) { Write-Wrapped '  - ' $note }
} elseif ($Report.Level -eq 1) {
    $rc = 1
    Show-Banner 'CAUTION' 'Yellow' 'Black'
    Write-Host 'What to do' -ForegroundColor White
    foreach ($note in $Report.Notes) { Write-Wrapped '  - ' $note }
} else {
    $rc = 0
    Show-Banner 'OK - NO PROBLEMS FOUND' 'Green' 'Black' 'ok'
    Write-Host 'You can use this Wi-Fi. Never click past a security warning, on any Wi-Fi.'
}

if ($Report.Checks.Count) {
    Write-Host ''
    Write-Host 'Checks' -ForegroundColor White
    foreach ($status in 'danger', 'caution', 'ok', 'info') {
        foreach ($check in $Report.Checks) { if ($check.Status -eq $status) { Write-Row $status $check.Label $check.Text } }
    }
}
if ($Report.Tip -and $Report.Level -lt 2) {
    Write-Host ''
    Write-Host 'Tip' -ForegroundColor White
    Write-Wrapped '  ! ' $Report.Tip
}
if ($Report.Facts.Count) {
    Write-Host ''
    Write-Host 'Details for IT' -ForegroundColor White
    foreach ($fact in $Report.Facts) { Write-Host ('  {0,-17} {1}' -f $fact.Label, $fact.Text) }
}
Write-Host ''
Write-Host "This catches common problems. It can't prove that a network is safe." -ForegroundColor DarkGray
exit $rc
