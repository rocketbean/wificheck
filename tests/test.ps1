# Windows tests: install, check, uninstall. This installs WifiCheck for the
# current user and removes it again, so it stops if a copy is already installed.
# Run: npm run test:windows
$ErrorActionPreference = 'Stop'
$built = Join-Path ([IO.Path]::GetTempPath()) 'wificheck built files'
$version = (Get-Content -Raw (Join-Path (Split-Path $PSScriptRoot) 'package.json') | ConvertFrom-Json).version
$installer = Join-Path $built "$version\Install WifiCheck.cmd"
$terminal = Join-Path $built "$version\wificheck.cmd"
$installDir = Join-Path $env:LOCALAPPDATA 'Programs\wificheck-terminal'
$command = Join-Path $installDir 'wificheck.cmd'
$stateFile = Join-Path $env:LOCALAPPDATA 'wificheck-data\networks.txt'
$links = 'Desktop', 'Programs' | ForEach-Object { Join-Path ([Environment]::GetFolderPath($_)) 'WifiCheck terminal.lnk' }
$script:failed = 0

if (Test-Path -LiteralPath $command) { throw "WifiCheck is already installed at $command. Remove it before testing." }

node (Join-Path (Split-Path $PSScriptRoot) 'scripts\build.mjs') --out $built
if ($LASTEXITCODE) { throw 'The build failed.' }

function Assert([string]$Name, [bool]$Passed, [string]$Output = '') {
    if ($Passed) { Write-Host "ok    $Name"; return }
    $script:failed++
    Write-Host "FAIL  $Name"
    if ($Output) { Write-Host $Output }
}
function Get-UserPath {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    try { [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames') } finally { $key.Close() }
}
function Invoke-Tool([string]$File, [string[]]$Arguments) {
    # The empty line answers "Press any key to continue"
    $text = ('' | & $File @Arguments) -join "`n"
    return @{ Code = $LASTEXITCODE; Text = $text }
}

$pathBefore = Get-UserPath
$env:WIFICHECK_LANG = 'en'

$run = Invoke-Tool $terminal '--help'
Assert 'terminal version' ($run.Code -eq 0 -and $run.Text -match '--install') $run.Text

$run = Invoke-Tool $terminal '--version'
Assert '--version' ($run.Code -eq 0 -and $run.Text.Contains("wificheck $version")) $run.Text

$run = Invoke-Tool $terminal '--about'
Assert '--about' ($run.Code -eq 0 -and $run.Text -match 'Nikko Mesina') $run.Text

# A made-up language, xx, with an accent, a quote and characters PowerShell treats as special
$project = Join-Path ([IO.Path]::GetTempPath()) 'wificheck translated'
[void](New-Item -ItemType Directory -Force $project)
[void](New-Item -ItemType Directory -Force (Join-Path $project 'app'))
Copy-Item -Recurse -Force (Join-Path (Split-Path $PSScriptRoot) 'app\src') (Join-Path $project 'app')
foreach ($part in 'src', 'scripts', 'locales', 'package.json', 'build.config.json') {
    Copy-Item -Recurse -Force (Join-Path (Split-Path $PSScriptRoot) $part) $project
}
$json = '{"help": {"home": "r\u00e9seau, c''est $HOME `n"}}'
[IO.File]::WriteAllText((Join-Path $project 'locales\xx.json'), $json)
[void](node (Join-Path $project 'scripts\build.mjs'))
$env:WIFICHECK_LANG = 'xx_ZZ.UTF-8'
$run = Invoke-Tool (Join-Path $project "dist\$version\wificheck.cmd") '--help'
$env:WIFICHECK_LANG = 'en'
# The accent can change on its way through the test's own console, so it isn't compared
Assert 'translated text' ($run.Code -eq 0 -and $run.Text.Contains('seau, c''est $HOME `n') -and $run.Text.Contains('remove WifiCheck')) $run.Text
Remove-Item -Recurse -Force $project

$run = Invoke-Tool $installer
Assert 'install' ($run.Code -eq 0) $run.Text
Assert 'command file exists' (Test-Path -LiteralPath $command)
foreach ($link in $links) { Assert "shortcut: $link" (Test-Path -LiteralPath $link) }
Assert 'added to PATH' ((Get-UserPath).Split(';') -contains $installDir)

$env:Path = "$env:Path;$(Get-UserPath)"
$run = Invoke-Tool 'wificheck' '--help'
Assert 'wificheck command' ($run.Code -eq 0 -and $run.Text -match '--uninstall') $run.Text

# This one uses the real network, so only a crash, a block or a false alarm fails
$run = Invoke-Tool 'wificheck'
Write-Host $run.Text
Assert "check finishes (exit code $($run.Code))" ($run.Code -in 0, 1, 3 -and $run.Text -match 'Details for IT' -and $run.Text -notmatch '(?m)^  Error ')

$run = Invoke-Tool 'wificheck' '--json'
$json = $run.Text | ConvertFrom-Json
Assert 'JSON' ($json.version -eq $version -and $json.result -in 'ok', 'caution', 'unknown' -and $json.checks.Count -gt 3) $run.Text

# 192.0.2.53 is reserved for documentation, so nothing ever answers there
$copy = Join-Path ([IO.Path]::GetTempPath()) 'wificheck-test.cmd'
$source = [IO.File]::ReadAllText($command)
$altered = $source.Replace('$KnownBad = @(', "`$KnownBad = @('192.0.2.53', ")
Assert 'test copy was altered' ($altered -ne $source)
[IO.File]::WriteAllText($copy, $altered)
$run = Invoke-Tool $copy '192.0.2.53'
Assert "known malicious DNS server (exit code $($run.Code), expected 2)" ($run.Code -eq 2 -and $run.Text -match 'DO NOT USE THIS WI-FI' -and
    $run.Text -match 'What this could mean' -and $run.Text.Contains('arin.net/rdap/?query=')) $run.Text
Remove-Item -LiteralPath $copy

# The test computer has nothing to mark, so this writes what a check would have offered
$stateDir = Split-Path $stateFile
[void](New-Item -ItemType Directory -Force $stateDir)
$row = "02-00-00-00-00-01`tfinding.wifiOpen`t-`tWi-Fi: open, with no password"
[IO.File]::WriteAllText((Join-Path $stateDir 'last.txt'), "$row`r`n")
$run = Invoke-Tool 'wificheck' @('--safe', '1')
Assert 'mark safe' ($run.Code -eq 0 -and $run.Text -match 'Marked safe: Wi-Fi') $run.Text
$run = Invoke-Tool 'wificheck' @('--ignore', '1')
Assert 'ignore replaces the earlier mark' ($run.Code -eq 0 -and [IO.File]::ReadAllText((Join-Path $stateDir 'marked.txt')) -eq "ignored`t$row`r`n") $run.Text
$name = '02-00-00-00-00-01/finding.wifiOpen'
$run = Invoke-Tool 'wificheck' @('--unmark', $name)
Assert 'unmark by name' ($run.Code -eq 0 -and -not [IO.File]::ReadAllText((Join-Path $stateDir 'marked.txt'))) $run.Text
$run = Invoke-Tool 'wificheck' @('--ignore', $name)
Assert 'mark by name' ($run.Code -eq 0 -and $run.Text -match 'Ignored: Wi-Fi') $run.Text
$run = Invoke-Tool 'wificheck' '--marked'
Assert 'list marks' ($run.Code -eq 0 -and $run.Text.Contains('1. Wi-Fi: open, with no password [ignored]')) $run.Text
$run = Invoke-Tool 'wificheck' @('--unmark', '2')
Assert 'wrong number' ($run.Code -eq 1) $run.Text
$run = Invoke-Tool 'wificheck' @('--unmark', '1')
Assert 'unmark' ($run.Code -eq 0 -and $run.Text -match 'removed') $run.Text

# The test computer has no Wi-Fi, so these run the comparing functions with made-up networks
$tree = [Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path $PSScriptRoot) 'src\windows.ps1'), [ref]$null, [ref]$null)
$needed = 'Get-SavedLine', 'Save-Line', 'Test-CanSave', 'Test-Ipv6Router', 'Test-NetworkName', 'Test-PrivateAddress'
$found = $tree.FindAll({ param($part) $part -is [Management.Automation.Language.FunctionDefinitionAst] -and $part.Name -in $needed }, $true)
& {
    foreach ($function in $found) { . ([ScriptBlock]::Create($function.Extent.Text)) }
    function t($Key) { $Key }
    function Add-Check($Status, $Label, $Finding) { $Report.Last = $Finding }
    function Add-Caution($Label, $Finding) { $Report.Last = "caution $Finding" }
    function Add-Detail { } ; function Add-Advice { } ; function Add-Meaning { } ; function Add-Fact { }
    $Report = @{ Level = 0; Finished = $true; Last = '' }
    $StateDir = $stateDir
    $NamesFile = Join-Path $stateDir 'names.txt'
    $Ipv6File = Join-Path $stateDir 'ipv6.txt'
    $a = '02-00-00-00-00-01'; $b = '02-00-00-00-00-02'
    foreach ($case in @(
        @('first visit', 'Office', 'WPA2-Personal', $a, 'finding.nameFirst'),
        @('same network', 'Office', 'WPA3-Personal', $a, 'finding.nameSame'),
        @('another router', 'Office', 'WPA2-Personal', $b, 'finding.nameOtherRouter'),
        @('weaker protection', 'Office', 'Open', $b, 'caution finding.nameWeaker'),
        @('weaker protection is not learned', 'Office', 'Open', $b, 'caution finding.nameWeaker'),
        @('hidden name', '', 'WPA2-Personal', $a, 'finding.nameHidden'))) {
        Test-NetworkName $case[1] $case[2] $case[3]
        Assert "Wi-Fi name: $($case[0])" ($Report.Last -eq $case[4]) $Report.Last
    }
    foreach ($case in @(
        @('none', $a, @(), 'finding.ipv6None'),
        @('same router', $a, @($a), 'finding.ipv6Same'),
        @('new router', $a, @($a, $b), 'caution finding.ipv6New'),
        @('different on the first visit', $b, @($a), 'finding.ipv6Other'),
        @('known different router', $b, @($a), 'finding.ipv6Other'))) {
        Test-Ipv6Router $case[1] $case[2]
        Assert "IPv6: $($case[0])" ($Report.Last -eq $case[3]) $Report.Last
    }
    Assert 'private IPv6 addresses' ((Test-PrivateAddress 'fd00::9') -and (Test-PrivateAddress 'fe80::1') -and (Test-PrivateAddress '::') -and
        -not (Test-PrivateAddress '2606:4700::1'))
}

$run = Invoke-Tool 'wificheck' '--forget'
Assert '--forget' ($run.Code -eq 0 -and -not (Test-Path -LiteralPath $stateDir)) $run.Text

$run = Invoke-Tool $command '--uninstall'
Assert 'uninstall' ($run.Code -eq 0) $run.Text
Assert 'files removed' (-not (Test-Path -LiteralPath $installDir))
foreach ($link in $links) { Assert "shortcut removed: $link" (-not (Test-Path -LiteralPath $link)) }
Assert 'PATH restored' ((Get-UserPath).TrimEnd(';') -eq $pathBefore.TrimEnd(';'))

Remove-Item -LiteralPath $built -Recurse

Write-Host ''
if ($script:failed) { Write-Host "$($script:failed) failed."; exit 1 }
Write-Host 'All tests passed.'
