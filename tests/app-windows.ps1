# Installs the built Windows app next to the terminal version, opens it, waits for an automatic
# check, and removes both. Use a test computer: it replaces an installed WifiCheck.
# Usage: tests\app-windows.ps1 <folder with the installer> <folder for screenshots>
param([string]$Files, [string]$Shots)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[void](New-Item -ItemType Directory -Force $Shots)
$Shots = (Resolve-Path $Shots).Path
$settings = Join-Path $env:APPDATA 'io.github.rocketbean.wificheck\settings.json'

function Save-Screen([string]$Name) {
    $area = [Windows.Forms.SystemInformation]::VirtualScreen
    $image = New-Object Drawing.Bitmap $area.Width, $area.Height
    [Drawing.Graphics]::FromImage($image).CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
    $image.Save((Join-Path $Shots "$Name.png"))
}
function Assert([string]$Name, [bool]$Ok) {
    if ($Ok) { "ok    $Name"; return }
    Save-Screen 'failed'
    throw "FAIL  $Name"
}
function Test-Checking {
    [bool](Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like '*WIFICHECK_FILE*' })
}
function Get-Uninstaller {
    Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -eq 'WifiCheck' }
}

$version = (Get-Content -Raw (Join-Path $PSScriptRoot '..\package.json') | ConvertFrom-Json).version
Push-Location (Join-Path $PSScriptRoot '..')
npm run build:terminal | Out-Null
$terminal = (Resolve-Path "dist\$version\wificheck.cmd").Path
Pop-Location
cmd /c "`"$terminal`" --install < nul" | Out-Null
$terminalIcon = Join-Path ([Environment]::GetFolderPath('Desktop')) 'WifiCheck terminal.lnk'
Assert 'install the terminal version' (Test-Path -LiteralPath $terminalIcon)

Start-Process @(Get-ChildItem $Files -Recurse -Filter *.exe)[0].FullName -ArgumentList '/S' -Wait
$entry = Get-Uninstaller
Assert 'install the app' ([bool]$entry)
$folder = $entry.InstallLocation.Trim('"')
$exe = Join-Path $folder 'wificheck-app.exe'
Assert 'the app is where Windows says' (Test-Path -LiteralPath $exe)

# Removing the terminal version must leave the app alone
cmd /c "`"$terminal`" --uninstall < nul" | Out-Null
Assert 'remove the terminal version' (-not (Test-Path -LiteralPath $terminalIcon))
Assert 'the app survives removing the terminal version' (Test-Path -LiteralPath $exe)
Assert 'the app keeps its Start menu entry' ([bool](Get-ChildItem ([Environment]::GetFolderPath('Programs')) -Recurse -Filter 'WifiCheck.lnk'))

[void](New-Item -ItemType Directory -Force (Split-Path $settings))
[IO.File]::WriteAllText($settings, '{"auto":true}')
$app = Start-Process $exe -PassThru
$started = $false
$finished = $false
for ($i = 0; $i -lt 180 -and -not $finished; $i++) {
    Start-Sleep 1
    if ($i -eq 5) { Save-Screen 'opened' }
    Assert 'the app is running' (-not $app.HasExited) | Out-Null
    $checking = Test-Checking
    $finished = $started -and -not $checking
    $started = $started -or $checking
}
Assert 'an automatic check starts' $started
Assert 'the check finishes' $finished
Start-Sleep 3
Save-Screen 'checked'
Assert 'the app is still running' (-not $app.HasExited)
Stop-Process -Id $app.Id
$app.WaitForExit()

Start-Process (Get-Uninstaller).UninstallString.Trim('"') -ArgumentList '/S' -Wait
for ($i = 0; $i -lt 30 -and (Test-Path -LiteralPath $exe); $i++) { Start-Sleep 1 }   # the uninstaller continues in a copy of itself
Assert 'remove the app' (-not (Test-Path -LiteralPath $exe))
