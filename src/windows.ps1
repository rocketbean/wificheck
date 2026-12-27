# Everything below is PowerShell. It works with the version built in to Windows.
$ErrorActionPreference = 'Stop'

# ---- Messages ----
# @MESSAGES@ The build puts the text from locales/*.json here

# WIFICHECK_LANG wins over the Windows language. A message without a translation stays in English
$Messages = $AllMessages['en'].Clone()
$language = if ($env:WIFICHECK_LANG) { $env:WIFICHECK_LANG -replace '[.@].*' -replace '_', '-' } else { $PSUICulture }
foreach ($name in $language.Split('-')[0], $language) {   # pt, then pt-BR
    if ($AllMessages.ContainsKey($name)) { foreach ($key in $AllMessages[$name].Keys) { $Messages[$key] = $AllMessages[$name][$key] } }
}
function t([string]$Key, [hashtable]$Values = @{}) {
    $text = $Messages[$Key]
    foreach ($name in $Values.Keys) { $text = $text.Replace("{$name}", [string]$Values[$name]) }
    return $text
}
function Say([string]$Key, [hashtable]$Values = @{}) { Write-Host (t $Key $Values) }
function Write-Wrapped([string]$Lead, [string]$Text) {
    $line = $Lead
    foreach ($word in $Text.Split(' ')) {
        if ($line.Trim() -and $line.Length + $word.Length -gt 72) { Write-Host $line.TrimEnd(); $line = ' ' * $Lead.Length }
        $line += "$word "
    }
    Write-Host $line.TrimEnd()
}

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
        if ($folder) { Join-Path $folder 'WifiCheck terminal.lnk' }
    }
}

# ---- Built-in Windows parts the check needs. Returns what is missing or blocked ----
function Get-MissingParts {
    if ($PSVersionTable.PSVersion.Major -lt 5) { t 'missing.powershell' @{ version = $PSVersionTable.PSVersion } }
    foreach ($name in 'Get-Random', 'Get-ItemProperty', 'Select-Object', 'Select-String', 'Sort-Object', 'Where-Object') {
        if (-not (Get-Command $name -ErrorAction SilentlyContinue)) { t 'missing.powershellCommand' @{ name = $name } }
    }
    try {
        $socket = New-Object Net.Sockets.Socket([Net.Sockets.AddressFamily]::InterNetwork,
            [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp)
        $socket.Close()
    } catch { t 'missing.network' }
    try { [void][Security.Authentication.SslProtocols]::Tls12 } catch { t 'missing.tls' }
}
function Show-MissingParts($Parts) {
    Write-Host ''
    Write-Wrapped '' (t 'missing.windows')
    Write-Host ''
    Say 'missing.tellIt'
    Write-Host "  $(t 'missing.needs')"
    foreach ($part in $Parts) { Write-Host "    - $part" }
}

$InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\wificheck-terminal'
$Target = Join-Path $InstallDir 'wificheck.cmd'
$Json = $false
$Arguments = @(([string]$env:WIFICHECK_DNS).Split(' ') | Where-Object { $_ })
$FirstArg = [string]$Arguments[0]
$SecondArg = [string]$Arguments[1]

$StateDir = Join-Path $env:LOCALAPPDATA 'wificheck-data'
$StateFile = Join-Path $StateDir 'networks.txt'   # one line per router: hardware address, tab, DNS servers
$NamesFile = Join-Path $StateDir 'names.txt'      # one line per Wi-Fi name: name, protection (0 none, 1 WEP, 2 WPA), routers
$Ipv6File = Join-Path $StateDir 'ipv6.txt'        # one line per router: hardware address, then those of the IPv6 routers seen with it
$LastFile = Join-Path $StateDir 'last.txt'        # what the last check offered to mark: router, finding, details, text
$MarkedFile = Join-Path $StateDir 'marked.txt'    # what the user marked: safe or ignored, then the same four columns
function Clear-Networks {
    foreach ($file in $StateFile, $NamesFile, $Ipv6File, $LastFile, $MarkedFile) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file } }
    if ((Test-Path -LiteralPath $StateDir) -and -not (Get-ChildItem -LiteralPath $StateDir -Force)) { Remove-Item -LiteralPath $StateDir }
}

# ---- What the user marked safe or ignored ----
function Read-Rows([string]$Path, [int]$Columns) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    foreach ($line in [IO.File]::ReadAllLines($Path)) { if ($line.Split("`t").Count -eq $Columns) { $line } }
}
function Get-RowNumber([string]$Text, [string[]]$Rows) {   # 0 when there's no such row
    # router/finding, which the app uses because numbers change with every check
    for ($n = 0; $n -lt $Rows.Count; $n++) {
        $part = $Rows[$n].Split("`t")
        if ("$($part[0])/$($part[1])" -eq $Text) { return $n + 1 }
    }
    $number = 0
    if ([int]::TryParse($Text, [ref]$number) -and $number -ge 1 -and $number -le $Rows.Count) { return $number }
    return 0
}
function Save-Marks([string[]]$Rows) {
    try { [IO.File]::WriteAllLines($MarkedFile, $Rows) } catch {
        Say 'mark.failed' @{ path = $MarkedFile }
        exit 1
    }
}
if ($FirstArg -in '--safe', '--ignore') {
    $rows = @(Read-Rows $LastFile 4)
    $number = Get-RowNumber $SecondArg $rows
    if (-not $number) { Say 'mark.noItem'; exit 1 }
    $router, $finding, $details, $text = $rows[$number - 1].Split("`t")
    # Replace an earlier mark for the same item
    $keep = @(Read-Rows $MarkedFile 5 | Where-Object {
        $old = $_.Split("`t")
        $old[1] -ne $router -or $old[2] -ne $finding -or $old[3] -cne $details
    })
    $tag = if ($FirstArg -eq '--safe') { 'safe' } else { 'ignored' }
    Save-Marks ($keep + "$tag`t$($rows[$number - 1])")
    if ($tag -eq 'safe') { Say 'mark.savedSafe' @{ item = $text } } else { Say 'mark.savedIgnored' @{ item = $text } }
    Say 'mark.undo' @{ command = "wificheck --unmark $($keep.Count + 1)" }
    exit 0
}
if ($FirstArg -eq '--marked') {
    $rows = @(Read-Rows $MarkedFile 5)
    if (-not $rows.Count) { Say 'mark.none' }
    for ($n = 0; $n -lt $rows.Count; $n++) {
        $tag, $router, $finding, $details, $text = $rows[$n].Split("`t")
        $tag = if ($tag -eq 'safe') { t 'mark.safe' } else { t 'mark.ignored' }
        Write-Host "  $($n + 1). $(t 'mark.listed' @{ item = $text; tag = $tag; router = $router })"
    }
    exit 0
}
if ($FirstArg -eq '--unmark') {
    $rows = @(Read-Rows $MarkedFile 5)
    if ($SecondArg -eq 'all') { $rows = @() }
    elseif ($SecondArg -like '*/finding.*') {   # router/finding, from the app
        $rows = @($rows | Where-Object { $part = $_.Split("`t"); "$($part[1])/$($part[2])" -ne $SecondArg })
    }
    else {
        $number = Get-RowNumber $SecondArg $rows
        if (-not $number) { Say 'mark.noMark' @{ command = 'wificheck --marked' }; exit 1 }
        $rows = @(for ($n = 0; $n -lt $rows.Count; $n++) { if ($n -ne $number - 1) { $rows[$n] } })
    }
    if (Test-Path -LiteralPath $MarkedFile) { Save-Marks $rows }
    Say 'mark.removed'
    exit 0
}

if ($FirstArg -eq '--forget') {
    Clear-Networks
    Say 'start.forgotten'
    exit 0
}
if ($FirstArg -eq '--version') { Write-Host 'wificheck @VERSION@'; exit 0 }
if ($FirstArg -eq '--about') {
    Write-Host 'wificheck @VERSION@'
    Say 'about.tagline'
    Write-Host ''
    foreach ($line in @((t 'about.author'), 'Nikko Mesina'), @('GitHub', 'https://github.com/rocketbean'),
        @('LinkedIn', 'https://www.linkedin.com/in/castmonkeys/'),
        @((t 'about.source'), 'https://github.com/rocketbean/wificheck')) {
        Write-Host ('  {0,-17} {1}' -f $line)
    }
    exit 0
}
if ($FirstArg.StartsWith('-') -and $FirstArg -notin '--install', '--uninstall', '--home', '--json') {
    foreach ($line in @('wificheck', 'help.check'), @('wificheck --home', 'help.home'), @('wificheck --safe 1', 'help.safe'),
        @('wificheck --ignore 1', 'help.ignore'), @('wificheck --marked', 'help.marked'), @('wificheck --unmark 1', 'help.unmark'),
        @('wificheck --forget', 'help.forget'), @('wificheck --json', 'help.json'),
        @('wificheck --install', 'help.install'), @('wificheck --uninstall', 'help.uninstall'), @('wificheck --version', 'help.version'),
        @('wificheck --about', 'help.about')) {
        Write-Host ('{0,-22} {1}' -f $line[0], (t $line[1]))
    }
    exit 0
}

if ($FirstArg -eq '--uninstall') {
    $problems = @()
    try { Clear-Networks } catch { $problems += $StateFile }
    try { Update-UserPath $InstallDir $false } catch { $problems += (t 'install.pathEntry') }
    foreach ($link in Get-ShortcutPaths) {
        try { if (Test-Path -LiteralPath $link) { Remove-Item -LiteralPath $link } } catch { $problems += $link }
    }
    try {
        if (Test-Path -LiteralPath $Target) { Remove-Item -LiteralPath $Target }
        if ((Test-Path -LiteralPath $InstallDir) -and -not (Get-ChildItem -LiteralPath $InstallDir -Force)) { Remove-Item -LiteralPath $InstallDir }
    } catch { $problems += $Target }
    Write-Host ''
    if ($problems.Count) { Say 'install.removeFailed' @{ items = $problems -join ', ' }; exit 1 }
    Say 'install.removed'
    exit 0
}

if ($FirstArg -eq '--install' -or [IO.Path]::GetFileName($env:WIFICHECK_FILE) -like 'Install*') {
    Write-Host ''
    Say 'install.start'
    # Check first, so nothing is installed if it couldn't work
    $missing = @(Get-MissingParts)
    if ($missing.Count) {
        Show-MissingParts $missing
        Write-Host ''
        Say 'install.notInstalled'
        exit 1
    }
    try {
        if ((Test-Path -LiteralPath $Target) -and -not [IO.File]::ReadAllText($Target).Contains($Marker)) {
            throw (t 'install.otherFile' @{ path = $Target })
        }
        [void][IO.Directory]::CreateDirectory($InstallDir)
        [IO.File]::WriteAllText($Target, [IO.File]::ReadAllText($env:WIFICHECK_FILE))
    } catch {
        Say 'install.failed' @{ reason = $_.Exception.Message }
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
    Say 'install.done'
    if ($icon) { Write-Host "  - $(t 'install.desktop')" }
    if ($command) { Write-Host "  - $(t 'install.newTerminal' @{ command = 'wificheck' })" }
    if (-not $icon) { Say 'install.noIcon' }
    if (-not $command) { Say 'install.noCommand' }
    if (-not $icon -and -not $command) { Say 'install.openFile' @{ path = $Target } }
    Write-Host ''
    Say 'install.howToRemove' @{ command = 'wificheck --uninstall' }
    if ($icon -and $command) { exit 0 } else { exit 1 }
}


$KnownBad = @('83.141.73.50', '77.73.131.151', '147.45.69.3')
$Sites = @('aadcdn.msftauth.net', 'login.microsoftonline.com', 'accounts.google.com',
           'www.google.com', 'www.apple.com', 'github.com', 'www.paypal.com', 'www.facebook.com')
$HttpSites = @('github.com', 'www.paypal.com', 'www.facebook.com', 'login.microsoftonline.com')
$Tries = 3   # some bad servers only lie part of the time

$Report = @{ Level = 0; Finished = $true; Checks = @(); Facts = @(); Notes = @(); Tip = ''; Issuers = @{}; Meanings = @(); Suspects = @(); Details = @{}; Router = '' }

# The older Windows console has no check mark in its font, so only Windows Terminal gets one
$Symbols = $env:WT_SESSION -and -not [Console]::IsOutputRedirected
if ($Symbols) { $Marks = @{ ok = [string][char]0x2713; caution = '!'; danger = [string][char]0x2717; info = '-' } }
else { $Marks = @{ ok = '[OK]'; caution = '[!] '; danger = '[X] '; info = '[-] ' } }
$Colors = @{ ok = 'Green'; caution = 'Yellow'; danger = 'Red'; info = 'DarkGray' }

# Labels, findings and advice are message keys. $Values fills their placeholders
function Add-Check([string]$Status, [string]$Label, [string]$Finding, [hashtable]$Values = @{}) {
    $labelText = t $Label
    $text = t $Finding $Values
    # Several servers or sites can fail the same check. One row is enough, and the facts list each one
    if (@($Report.Checks | Where-Object { $_.Label -eq $labelText -and $_.Text -eq $text }).Count) { return }
    $Report.Checks += @{ Status = $Status; Finding = $Finding; Label = $labelText; Text = $text }
}
function Add-Fact([string]$Label, [string]$Text) { $Report.Facts += @{ Label = (t $Label); Text = $Text } }
function Add-Caution([string]$Label, [string]$Finding, [hashtable]$Values = @{}) {
    if ($Report.Level -lt 1) { $Report.Level = 1 }
    Add-Check 'caution' $Label $Finding $Values
}
function Add-Detail([string]$Finding, [string]$Value) {   # what a mark must match exactly
    $Report.Details[$Finding] = @($Report.Details[$Finding] | Where-Object { $_ }) + $Value
}
function Add-Advice([string]$Key, [hashtable]$Values = @{}) {
    $note = t $Key $Values
    if ($Report.Notes -notcontains $note) { $Report.Notes += $note }
}
function Add-Danger([string]$Label, [string]$Finding) {
    $Report.Level = 2
    Add-Check 'danger' $Label $Finding
}

function Add-Meaning([string]$Key) {
    $text = t $Key
    if ($Report.Meanings -notcontains $text) { $Report.Meanings += $text }
}
# Private addresses belong to this network, so a registry can't say who owns them
function Add-Suspect([string]$Ip) {
    if ($Ip -notmatch '^\d+\.\d+\.\d+\.\d+$' -or (Test-PrivateAddress $Ip)) { return }
    if ($Report.Suspects -notcontains $Ip) { $Report.Suspects += $Ip }
}

function Test-PrivateAddress([string]$Ip) {
    $address = [Net.IPAddress]::Parse($Ip)
    $b = $address.GetAddressBytes()
    if ($b.Count -eq 16) {
        return $Ip -in '::', '::1' -or $address.IsIPv6LinkLocal -or $address.IsIPv6SiteLocal -or ($b[0] -band 254) -eq 252
    }
    return ($b[0] -in 0, 10, 127, 255) -or
           ($b[0] -eq 169 -and $b[1] -eq 254) -or
           ($b[0] -eq 192 -and $b[1] -eq 168) -or
           ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or
           ($b[0] -eq 100 -and $b[1] -ge 64 -and $b[1] -le 127) -or
           ($b[0] -eq 198 -and $b[1] -in 18, 19)
}

# Ask one DNS server directly. Returns @{ Replied; Ips }
# Type 1 asks for IPv4 addresses, and 28 for IPv6
function Invoke-DnsQuery([string]$Server, [string]$Name, [int]$Wanted = 1) {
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
            if ($type -eq 28 -and $Wanted -eq 28 -and $length -eq 16 -and ($pos + 16) -le $size) {
                $found = New-Object Net.IPAddress (,[byte[]]$reply[$pos..($pos + 15)])
                if (-not $found.IsIPv4MappedToIPv6) { $answer.Ips += $found.ToString() }
            }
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
        $client = New-Object Net.Sockets.TcpClient ([Net.IPAddress]::Parse($Ip).AddressFamily)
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

# Hardware addresses of the IPv6 routers on the connections that lead to the internet, or 'unknown'
function Get-Ipv6Routers {
    $found = @()
    foreach ($nic in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($nic.OperationalStatus -ne 'Up') { continue }
        $gateways = @($nic.GetIPProperties().GatewayAddresses | ForEach-Object { $_.Address })
        # A VPN has its own gateways, so only connections with an ordinary router count
        if (-not @($gateways | Where-Object { $_.AddressFamily -eq 'InterNetwork' -and "$_" -ne '0.0.0.0' }).Count) { continue }
        foreach ($gateway in $gateways) {
            $address = "$gateway".Split('%')[0]
            if ($gateway.AddressFamily -ne 'InterNetworkV6' -or $address -eq '::') { continue }
            $entry = Get-NetNeighbor -AddressFamily IPv6 -IPAddress $address -ErrorAction SilentlyContinue |
                Where-Object { $_.LinkLayerAddress -match '^[0-9A-Fa-f]{2}(-[0-9A-Fa-f]{2}){5}$' -and $_.LinkLayerAddress -ne '00-00-00-00-00-00' } |
                Select-Object -First 1
            if ($entry) { $found += $entry.LinkLayerAddress.ToLower() } else { $found += 'unknown' }
        }
    }
    return @($found | Select-Object -Unique)
}

# Small files with one line per item. The first column names it
function Get-SavedLine([string]$File, [string]$First) {
    if (-not (Test-Path -LiteralPath $File)) { return $null }
    foreach ($line in [IO.File]::ReadAllLines($File)) {
        $parts = $line.Split([char[]]"`t", 2)
        if ($parts.Count -eq 2 -and $parts[0] -ceq $First) { return $parts[1] }
    }
}
function Save-Line([string]$File, [string]$First, [string]$Rest) {
    [void][IO.Directory]::CreateDirectory($StateDir)
    $lines = @()
    if (Test-Path -LiteralPath $File) { $lines = @([IO.File]::ReadAllLines($File) | Where-Object { $_.Split("`t")[0] -cne $First }) }
    [IO.File]::WriteAllLines($File, [string[]]($lines + "$First`t$Rest"))
}
function Test-CanSave { return $Report.Level -lt 2 -and $Report.Finished }

# Is another device handling the IPv6 traffic? (fake router advertisements)
# A different device alone is normal on some networks. One that wasn't there before isn't
function Test-Ipv6Router([string]$Mac, $Routers) {
    $others = @($Routers | Where-Object { $_ -and $_ -notin $Mac, 'unknown' })
    $saved = Get-SavedLine $Ipv6File $Mac
    $new = @()
    if ($saved) { $new = @($others | Where-Object { $saved.Split(' ') -notcontains $_ }) }
    if ($new.Count) {
        Add-Caution 'label.ipv6' 'finding.ipv6New'
        Add-Detail 'finding.ipv6New' ($new -join ' ')
        Add-Advice 'advice.ipv6New'
        Add-Meaning 'meaning.router'
        Add-Fact 'label.ipv6' (t 'fact.ipv6Routers' @{ new = $new -join ' '; router = $Mac })
        return
    }
    if (-not @($Routers).Count) { Add-Check 'info' 'label.ipv6' 'finding.ipv6None' }
    elseif ($Routers -contains 'unknown') { Add-Check 'info' 'label.ipv6' 'finding.ipv6Unknown' }
    elseif ($others.Count) { Add-Check 'info' 'label.ipv6' 'finding.ipv6Other' }
    else { Add-Check 'ok' 'label.ipv6' 'finding.ipv6Same' }
    # 'none' records a visit, so a device that appears later is noticed
    if (-not $saved -and (Test-CanSave)) { Save-Line $Ipv6File $Mac ((@('none') + $others) -join ' ') }
}

# Is this a copy of a Wi-Fi used before?
# Large networks have many routers with one name, so only weaker protection is a warning
function Test-NetworkName([string]$Name, [string]$Security, [string]$Mac) {
    if (-not $Security) { return }
    if (-not $Name) { Add-Check 'info' 'label.network' 'finding.nameHidden'; return }
    if ($Security -match 'WPA|802\.1X') { $protection = 2 }
    elseif ($Security -match 'WEP') { $protection = 1 }
    elseif ($Security -match 'OWE|^(Open|None)$') { $protection = 0 }
    else { return }
    if (-not $Mac) { return }
    $before = $null
    $seen = @()
    $saved = Get-SavedLine $NamesFile $Name
    if ($saved) {
        $part = $saved.Split("`t")
        $before = [int]$part[0]
        $seen = @($part[1].Split(' '))
    }
    if ($null -ne $before -and $protection -lt $before) {
        Add-Caution 'label.network' 'finding.nameWeaker'
        Add-Detail 'finding.nameWeaker' "$before $protection"
        Add-Advice 'advice.nameWeaker'
        Add-Meaning 'meaning.nameWeaker'
        return
    }
    $known = $seen -contains $Mac
    $canSave = Test-CanSave
    if ($canSave -and (-not $known -or $protection -ne $before)) {
        if (-not $known) { $seen += $Mac }
        Save-Line $NamesFile $Name "$protection`t$($seen -join ' ')"
    }
    if ($known) { Add-Check 'ok' 'label.network' 'finding.nameSame' }
    elseif ($null -ne $before) { Add-Check 'info' 'label.network' 'finding.nameOtherRouter' }
    elseif ($canSave) { Add-Check 'info' 'label.network' 'finding.nameFirst' }
}

# Is another device posing as the router? (ARP spoofing)
function Test-RouterIdentity($Routers, $Before, $After) {
    $checked = 0
    $problem = $false
    foreach ($router in $Routers) {
        $mac = $After[$router]
        if (-not $mac) { continue }
        $checked++
        $twins = @($After.Keys | Where-Object { $_ -ne $router -and $After[$_] -eq $mac } | Sort-Object)
        if ($twins.Count) {
            $problem = $true
            Add-Caution 'label.router' 'finding.routerShared'
            Add-Detail 'finding.routerShared' ($twins -join ' ')
            Add-Advice 'advice.router'
            Add-Meaning 'meaning.router'
            Add-Fact 'label.router' (t 'fact.sameAddress' @{ router = $router; hardware = $mac; others = $twins -join ' ' })
        } elseif ($Before[$router] -and $Before[$router] -ne $mac) {
            $problem = $true
            Add-Caution 'label.router' 'finding.routerChanged'
            Add-Detail 'finding.routerChanged' $Before[$router]
            Add-Advice 'advice.router'
            Add-Meaning 'meaning.router'
            Add-Fact 'label.router' (t 'fact.changedAddress' @{ router = $router; before = $Before[$router]; after = $mac })
        }
    }
    if ($checked -eq 0) { Add-Check 'info' 'label.router' 'finding.routerUnknown' }
    elseif (-not $problem) { Add-Check 'ok' 'label.router' 'finding.routerOk' }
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
    Say 'home.title'
    Write-Host ''
    $router = @(Get-RouterAddresses | Where-Object { Test-PrivateAddress $_ }) | Select-Object -First 1
    if (-not $router) {
        Write-Wrapped '' (t 'home.noRouter')
        return 3
    }
    Write-Wrapped '' (t 'home.warning' @{ router = $router })
    Write-Host ''
    $yes = t 'home.yes'
    $answer = Read-Host (t 'home.confirm' @{ yes = $yes })
    if ("$answer".Trim() -notin $yes, 'yes') {
        Write-Host ''
        Say 'home.stopped'
        return 3
    }

    Write-Host ''
    Say 'home.checkingRouter'
    $risky = 0
    foreach ($feature in @(
        @(21, 'home.ftp', 'home.ftpAdvice'),
        @(22, 'home.ssh', 'home.sshAdvice'),
        @(23, 'home.telnet', 'home.telnetAdvice'),
        @(2323, 'home.telnet', 'home.telnetAdvice'),
        @(7547, 'home.tr069', 'home.tr069Advice'))) {
        if (Test-Port $router $feature[0]) {
            $risky++
            Write-Row 'caution' (t 'home.port' @{ number = $feature[0] }) (t 'home.isOn' @{ feature = (t $feature[1]) })
            Write-Wrapped '    ' (t $feature[2])
        }
    }
    if ($risky -eq 0) { Write-Row 'ok' (t 'label.router') (t 'home.nothingRisky') }

    Write-Host ''
    Say 'home.searching'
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
        if ($macs[$ip] -match '^.[26ae]') { $label = t 'home.privateAddress' }
        if ($ip -eq $router) { $label = t 'home.yourRouter' }
        Write-Host ('  {0,-16} {1,-18} {2}' -f $ip, $macs[$ip], $label)
    }
    Write-Host ''
    Say 'home.foundWindows' @{ count = $devices.Count }
    Write-Host ''
    Write-Host "$(t 'result.whatToDo'):"
    if ($risky -gt 0) { Write-Wrapped '  - ' (t 'home.turnOff') }
    Write-Wrapped '  - ' (t 'home.compare')
    Write-Wrapped '  - ' (t 'home.notYours')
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
function Write-Step([int]$Number, [string]$Key) { Write-Wrapped "  $Number. " (t $Key) }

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
    $wifiName = ''
    try {
        $wifi = @(netsh.exe wlan show interfaces 2>$null)
        $match = $wifi | Select-String '^\s*SSID\s*:\s(.+)$' | Select-Object -First 1
        if ($match) { $wifiName = $match.Matches[0].Groups[1].Value -replace '[\x00-\x1f\x7f]', '' }
        $match = $wifi | Select-String '^\s*Authentication\s*:\s*(.+)$' | Select-Object -First 1
        if ($match) { $security = $match.Matches[0].Groups[1].Value.Trim() }
    } catch { }
    if (-not $security) { Add-Check 'info' 'label.wifi' 'finding.wifiUnknown' }
    elseif ($security -match 'WEP') {
        Add-Caution 'label.wifi' 'finding.wifiWeak' @{ type = $security }
        Add-Detail 'finding.wifiWeak' $security
        Add-Advice 'advice.wifiWeak'
    } elseif ($security -match '^(Open|None)$') {
        Add-Caution 'label.wifi' 'finding.wifiOpen'
        Add-Advice 'advice.wifiOpen'
    } else { Add-Check 'ok' 'label.wifi' 'finding.wifiEncrypted' @{ type = $security } }
    # Nobody can detect silent listening, so say how exposed this Wi-Fi is to it
    if ($security -match 'Enterprise|802\.1X') { Add-Check 'info' 'label.listening' 'finding.listeningOwnKeys' }
    elseif ($security -match 'WPA2|WPA-|^WPA$') { Add-Check 'info' 'label.listening' 'finding.listeningMedium' }
    elseif ($security -match 'WPA3|OWE') { Add-Check 'info' 'label.listening' 'finding.listeningLow' }
    elseif ($security -match 'WEP|^(Open|None)$') { Add-Check 'info' 'label.listening' 'finding.listeningHigh' }

    try {
        $inet = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
        if ($inet.ProxyEnable -eq 1 -or $inet.AutoConfigURL) {
            Add-Caution 'label.proxy' 'finding.proxyOn'
            Add-Advice 'advice.proxy'
            # Without any user name and password in the address
            Add-Detail 'finding.proxyOn' ("$($inet.ProxyServer) $($inet.AutoConfigURL)" -replace '//[^/@]*@', '//')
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
    foreach ($s in $dns) {
        if ($KnownBad -notcontains $s) { continue }
        Add-Danger 'label.dnsServer' 'finding.dnsMalicious'
        Add-Fact 'label.maliciousDns' $s
        Add-Meaning 'meaning.dnsMalicious'
        Add-Suspect $s
    }
    Add-Fact 'label.dnsServers' ($dns -join ' ')

    # ---- Where does this network send well-known sites? ----
    $pairs = @{}
    foreach ($site in $Sites) {   # the way this computer's own programs do it
        try {
            foreach ($ip in [Net.Dns]::GetHostAddresses($site)) {
                if (-not $ip.IsIPv4MappedToIPv6) { $pairs["$site $("$ip".Split('%')[0])"] = $true }
            }
        } catch { }
    }
    $working = @()
    foreach ($s in $dns) {
        $alive = $false
        for ($n = 0; $n -lt 2 -and -not $alive; $n++) { $alive = (Invoke-DnsQuery $s 'www.google.com').Replied }
        if (-not $alive) { Add-Fact 'label.dnsServer' (t 'fact.noDirectAnswer' @{ server = $s }); continue }
        $working += $s
        $readable = 0
        foreach ($site in $Sites) {
            for ($n = 0; $n -lt $Tries; $n++) {
                foreach ($type in 1, 28) {
                    foreach ($ip in (Invoke-DnsQuery $s $site $type).Ips) { $pairs["$site $ip"] = $true; $readable++ }
                }
            }
        }
        if ($readable -eq 0) {
            $Report.Finished = $false
            Add-Fact 'label.dnsServer' (t 'fact.unreadable' @{ server = $s })
        }
    }

    # ---- Is the real site at that address? ----
    $good = 0
    $fake = 0
    $blocked = @()
    $noIpv6 = 0
    foreach ($pair in ($pairs.Keys | Sort-Object)) {
        $site, $ip = $pair.Split(' ')
        if ($KnownBad -contains $ip) {
            $fake++
            Add-Danger 'label.websites' 'finding.sitesFake'
            Add-Fact 'label.fakeServer' (t 'fact.knownBad' @{ site = $site; address = $ip })
            Add-Meaning 'meaning.sitesWrong'
            Add-Suspect $ip
        } elseif (Test-PrivateAddress $ip) {
            $blocked += $site
            Add-Detail 'finding.sitesPrivate' "$site $ip"
        } else {
            # Where IPv6 doesn't work, each address could take five seconds to fail
            if ($noIpv6 -ge 3 -and $ip.Contains(':')) { continue }
            $status = Test-Certificate $site $ip
            if ($status -eq 'noconnect' -and $ip.Contains(':')) { $noIpv6++ }
            if ($status -eq 'ok') { $good++ }
            elseif ($status -eq 'badcert' -and $portal -ne 'login') {
                $fake++
                Add-Danger 'label.websites' 'finding.sitesBadCertificate'
                Add-Fact 'label.badCertificate' "$site -> $ip"
                Add-Meaning 'meaning.sitesWrong'
                Add-Suspect $ip
            }
        }
    }
    if ($blocked.Count -gt 0) {
        Add-Fact 'label.privateAddress' (($blocked | Select-Object -Unique) -join ' ')
        Add-Caution 'label.websites' 'finding.sitesPrivate'
        Add-Advice 'advice.sitesPrivate'
    }
    if ($good -eq 0) {
        $Report.Finished = $false
        Add-Check 'info' 'label.websites' 'finding.sitesUnconfirmed'
    } elseif ($fake -eq 0) {
        Add-Check 'ok' 'label.websites' 'finding.sitesReal' @{ count = $good }
    }

    # ---- Is something opening secure traffic with a certificate this computer trusts? ----
    # Unrelated companies use different issuers, so one issuer for all of them is odd
    if ($Report.Issuers.Count -ge 5) {
        $names = @($Report.Issuers.Values | Sort-Object -Unique)
        if ($names.Count -eq 1) {
            Add-Caution 'label.secureTraffic' 'finding.trafficInspected' @{ name = $names[0] }
            Add-Detail 'finding.trafficInspected' $names[0]
            Add-Advice 'advice.trafficInspected'
            Add-Meaning 'meaning.trafficInspected'
        } else { Add-Check 'ok' 'label.secureTraffic' 'finding.trafficClean' }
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
        if ($down.Count -ge 2) { Add-Danger 'label.securePages' 'finding.pagesInsecure' }
        elseif ($down.Count -eq 1) {
            Add-Caution 'label.securePages' 'finding.pagesOneInsecure'
            Add-Detail 'finding.pagesOneInsecure' $down[0]
            Add-Advice 'advice.pagesOneInsecure'
        } elseif ($secure -gt 0) { Add-Check 'ok' 'label.securePages' 'finding.pagesSecure' @{ count = $secure } }
        if ($down.Count) {
            Add-Fact 'label.insecurePages' ($down -join ' ')
            Add-Meaning 'meaning.pagesInsecure'
        }
    }

    # ---- This computer's own firewall (a tip, since it isn't about the network) ----
    try {
        $off = @(Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { "$($_.Enabled)" -eq 'False' })
        if ($off.Count) {
            Add-Fact 'label.firewall' (t 'fact.firewallOffFor' @{ profiles = ($off | ForEach-Object { $_.Name }) -join ' ' })
            $Report.Tip = t 'advice.firewallWindows'
        } else { Add-Check 'ok' 'label.firewall' 'finding.firewallOn' }
    } catch { Add-Check 'info' 'label.firewall' 'finding.firewallUnknown' }

    # ---- Does DNS make up answers? ----
    if ($portal -ne 'login') {
        $madeUp = 'zz' + [Guid]::NewGuid().ToString('N').Substring(0, 20) + '.com'
        foreach ($s in $working) {
            for ($n = 0; $n -lt $Tries; $n++) {
                if ((Invoke-DnsQuery $s $madeUp).Ips.Count -gt 0) {
                    Add-Fact 'label.madeUpAnswers' (t 'fact.madeUpBy' @{ server = $s })
                    Add-Caution 'label.dnsAnswers' 'finding.dnsMadeUp'
                    Add-Detail 'finding.dnsMadeUp' $s
                    Add-Advice 'advice.dnsMadeUp'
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
    $Report.Router = $mac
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
                    Add-Fact 'label.newDns' ($added -join ' ')
                    Add-Fact 'label.previousDns' ($known -join ' ')
                    Add-Caution 'label.dnsSettings' 'finding.dnsChanged'
                    Add-Detail 'finding.dnsChanged' ($added -join ' ')
                    if ($Json) { Add-Advice 'advice.dnsChangedApp' } else { Add-Advice 'advice.dnsChanged' @{ command = 'wificheck --forget' } }
                    Add-Meaning 'meaning.dnsChanged'
                    foreach ($s in $added) { Add-Suspect $s }
                } else { Add-Check 'ok' 'label.dnsSettings' 'finding.dnsSame' }
            } elseif ($Report.Level -lt 2 -and $Report.Finished) {
                [void][IO.Directory]::CreateDirectory($StateDir)
                [IO.File]::AppendAllText($StateFile, "$mac`t$($ownDns -join ' ')`r`n")
                Add-Check 'info' 'label.dnsSettings' 'finding.dnsFirstVisit'
            }
        } catch { Add-Check 'info' 'label.dnsSettings' 'finding.dnsNotCompared' }
    }

    if ($mac) {
        try { Test-Ipv6Router $mac @(Get-Ipv6Routers) } catch { Add-Check 'info' 'label.ipv6' 'finding.ipv6Unknown' }
    }
    # The check goes on if the file of names can't be read or saved
    try { Test-NetworkName $wifiName $security $mac } catch { }
    return $portal
}

if ($FirstArg -eq '--home') { exit (Invoke-HomeScan) }
if ($FirstArg -eq '--json') {
    $Json = $true
    function Write-Host { }   # hides the normal text, so only the JSON is printed
}
function Write-Json([string]$Result, [string]$Reason) {
    $text = ConvertTo-Json -Compress -Depth 4 ([ordered]@{
        version = '@VERSION@'
        result = $Result
        reason = $Reason
        router = [string]$Report.Router
        checks = @($Report.Checks | ForEach-Object {
            [ordered]@{ status = $_.Status; finding = $_.Finding; label = $_.Label; text = $_.Plain; tag = [string]$_.Tag; id = [string]$_.Id }
        })
        facts = @($Report.Facts | ForEach-Object { [ordered]@{ label = $_.Label; text = $_.Text } })
        advice = @($Report.Notes)
        meanings = @($Report.Meanings)
        tip = $Report.Tip
        suspects = @($Report.Suspects)
    })
    # The console can change other characters, so they're written as \uXXXX
    [Console]::Out.WriteLine([regex]::Replace($text, '[^\x20-\x7e]', { param($m) '\u{0:x4}' -f [int][char]$m.Value }))
}

Write-Host ''
Say 'start.checkingWindows'
$missing = @(Get-MissingParts)
if ($missing.Count) {
    Show-Banner (t 'result.notChecked') 'Yellow' 'Black'
    Say 'result.notCheckedAdvice'
    Show-MissingParts $missing
    if ($Json) { Write-Json 'unknown' 'tools' }
    exit 3
}
$portal = 'offline'
try { $portal = Invoke-Check } catch {
    $Report.Finished = $false
    Add-Fact 'label.error' $_.Exception.Message
}

# A mark counts only for this router, this finding and exactly these details.
# Control characters are removed because the network chooses some of this text
$marks = @{}
foreach ($line in @(Read-Rows $MarkedFile 5)) {
    $tag, $router, $finding, $details, $text = $line.Split("`t")
    $marks["$router`t$finding`t$details"] = $tag
}
$unmarked = @()
foreach ($check in $Report.Checks) {
    $check.Plain = $check.Text
    if ($check.Status -ne 'caution') { continue }
    $details = ((@($Report.Details[$check.Finding] | Where-Object { $_ } | Sort-Object -Unique) -join ' ') -replace '\p{Cc}').Trim()
    if (-not $details) { $details = '-' }
    $item = "$($Report.Router)`t$($check.Finding)`t$details"
    if ($Report.Router) {
        $check.Id = "$($Report.Router)/$($check.Finding)"
        $check.Tag = $marks[$item]
    }
    if ($check.Tag) { $check.Text += "  [$(if ($check.Tag -eq 'safe') { t 'mark.safe' } else { t 'mark.ignored' })]" }
    else { $unmarked += "$item`t$("$($check.Label): $($check.Text)" -replace '\p{Cc}')" }
}

if ($Report.Level -eq 2) {
    $rc = 2
    Show-Banner (t 'result.danger') 'DarkRed' 'White' 'danger'
    Write-Host (t 'result.whatToDo') -ForegroundColor White
    Write-Step 1 'result.dangerDisconnect'
    Write-Step 2 'result.dangerNoSignIn'
    Write-Step 3 'result.dangerTellIt'
    Write-Step 4 'result.dangerClickedPast'
} elseif (-not $Report.Finished) {
    $rc = 3
    Show-Banner (t 'result.notChecked') 'Yellow' 'Black'
    Write-Host (t 'result.whatToDo') -ForegroundColor White
    if ($portal -eq 'login') {
        Write-Step 1 'result.loginPage'
        Write-Wrapped '     ' (t 'result.loginPassword')
        Write-Step 2 'result.loginRunAgain'
    } else {
        Write-Step 1 'result.offlineConnect'
        Write-Step 2 'result.offlineHotspot'
    }
    foreach ($note in $Report.Notes) { Write-Wrapped '  - ' $note }
} elseif ($Report.Level -eq 1) {
    $rc = 1
    Show-Banner (t 'result.caution') 'Yellow' 'Black'
    if (-not $unmarked.Count) { Say 'mark.allMarked'; Write-Host '' }
    Write-Host (t 'result.whatToDo') -ForegroundColor White
    foreach ($note in $Report.Notes) { Write-Wrapped '  - ' $note }
} else {
    $rc = 0
    Show-Banner (t 'result.ok') 'Green' 'Black' 'ok'
    Say 'result.okAdvice'
}

if ($Report.Meanings.Count) {
    if ($Report.Level -eq 2) { Add-Meaning 'meaning.notStolen' }
    Write-Host ''
    Write-Host (t 'meaning.title') -ForegroundColor White
    foreach ($text in $Report.Meanings) { Write-Wrapped '  - ' $text }
}
if ($Report.Checks.Count) {
    Write-Host ''
    Write-Host (t 'result.checks') -ForegroundColor White
    foreach ($status in 'danger', 'caution', 'ok', 'info') {
        foreach ($check in $Report.Checks) { if ($check.Status -eq $status) { Write-Row $status $check.Label $check.Text } }
    }
}
if ($Report.Tip -and $Report.Level -lt 2) {
    Write-Host ''
    Write-Host (t 'result.tip') -ForegroundColor White
    Write-Wrapped '  ! ' $Report.Tip
}
if ($Report.Facts.Count) {
    Write-Host ''
    Write-Host (t 'result.details') -ForegroundColor White
    foreach ($fact in $Report.Facts) { Write-Host ('  {0,-17} {1}' -f $fact.Label, $fact.Text) }
}
# Only a CAUTION result offers this, so signs of tampering can't be hidden
$offer = $rc -eq 1 -and $Report.Router -and $unmarked.Count
try {
    if (Test-Path -LiteralPath $LastFile) { Remove-Item -LiteralPath $LastFile }
    if ($offer) {
        [void][IO.Directory]::CreateDirectory($StateDir)
        [IO.File]::WriteAllLines($LastFile, [string[]]$unmarked)
    }
} catch { $offer = $false }
if ($offer) {
    Write-Host ''
    Write-Host (t 'mark.title') -ForegroundColor White
    for ($n = 0; $n -lt $unmarked.Count; $n++) { Write-Host "  $($n + 1). $($unmarked[$n].Split("`t")[3])" }
    Write-Wrapped '  ' (t 'mark.howSafe' @{ command = 'wificheck --safe 1' })
    Write-Wrapped '  ' (t 'mark.howIgnore' @{ command = 'wificheck --ignore 1' })
    Write-Wrapped '  ' (t 'mark.stillListed')
}
if ($Report.Suspects.Count) {   # only links, so wificheck itself never contacts the registry
    Write-Host ''
    Write-Host (t 'lookup.title') -ForegroundColor White
    foreach ($ip in $Report.Suspects) { Write-Host "  https://search.arin.net/rdap/?query=$ip" }
    Write-Wrapped '  ' (t 'lookup.help')
}
Write-Host ''
Write-Host (t 'result.limit') -ForegroundColor DarkGray
if ($Json) { Write-Json @('ok', 'caution', 'danger', 'unknown')[$rc] $(if ($rc -eq 3) { $portal }) }
exit $rc
