@echo off
rem  Check WiFi - is this network safe to use?   Windows, Mac and Linux
rem
rem  To install:
rem    Windows: double-click "Install WifiCheck.cmd"
rem    Mac:     double-click "Install WifiCheck.command"
rem    Linux:   run  bash "Install WifiCheck.command"
rem  Then use the "WifiCheck terminal" icon, or type  wificheck  in a terminal.
rem    wificheck --home       look closer at a network you own
rem    wificheck --forget     forget the networks it remembers
rem    wificheck --json       print the result for other programs
rem    wificheck --uninstall  remove it
rem
rem  This file is made by  npm run build . Edit the files in src instead.
rem
rem  Both files are identical. The script detects the system and runs the
rem  matching part. If its own name starts with "Install" it installs itself,
rem  otherwise it checks the network. Checking changes no settings. It saves
rem  small files on this computer: each router's address and DNS servers,
rem  and what you marked safe or ignored.
rem  The checker never asks for a password. On Linux only, the installer can
rem  add missing tools (curl, dig) if you say yes, and Linux then asks for
rem  your computer password. Windows and Mac need no extra tools.
rem  For IT: add DNS server addresses after the command to test those too.
setlocal
title Check WiFi
set "WIFICHECK_FILE=%~f0"
set "WIFICHECK_DNS=%*"
rem --json is for other programs, so it prints only the JSON and does not wait for a key
set "WIFICHECK_QUIET="
if "%~1"=="--json" set "WIFICHECK_QUIET=1"
setlocal EnableDelayedExpansion
rem One block, so Windows has read it all before an uninstall deletes this file
(
powershell.exe -NoLogo -NoProfile -Command "if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { exit 4 }; $t=[IO.File]::ReadAllText($env:WIFICHECK_FILE); $a=$t.IndexOf('#== WINDOWS '+'START'); $b=$t.IndexOf('#== WINDOWS '+'END'); & ([ScriptBlock]::Create($t.Substring($a,$b-$a)))"
set "RC=!ERRORLEVEL!"
if !RC! GTR 3 (
  echo.
  echo COULD NOT RUN - nothing was installed or checked
  echo This computer's settings don't let WifiCheck run.
  echo Please send a photo of this window to IT. Error code: !RC!
  echo Until then, use your phone's hotspot for work or banking.
)
if not defined WIFICHECK_QUIET (
  echo.
  pause
)
rem After an uninstall this file is gone, and exit /b would try to read it again.
rem A goto with no label leaves the script without reading it.
for %%R in (!RC!) do (goto) 2>nul & cmd /c exit %%R
)

