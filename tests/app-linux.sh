#!/usr/bin/env bash
# Installs the built Linux app, opens it on a virtual screen and waits for an automatic check.
# Usage: xvfb-run dbus-run-session bash tests/app-linux.sh <folder with the .deb and .AppImage> <folder for screenshots>
set -u
SHOTS=$2
# The AppImage folder also has the tools that built it
DEB=$(realpath "$(find "$1" -name 'WifiCheck_*.deb')"); APPIMAGE=$(realpath "$(find "$1" -name 'WifiCheck_*.AppImage')")
SETTINGS="$HOME/.config/io.github.rocketbean.wificheck/settings.json"
mkdir -p "$SHOTS" "${SETTINGS%/*}"
fail() { echo "FAIL  $1"; scrot "$SHOTS/failed.png"; exit 1; }
pass() { echo "ok    $1"; }

try_app() {  # name, command...
  local name=$1 app started=0 i; shift
  echo '{"auto":true}' > "$SETTINGS"
  "$@" & app=$!
  for i in $(seq 1 120); do
    sleep 1
    [ "$i" -eq 4 ] && scrot "$SHOTS/$name-opened.png"
    kill -0 "$app" 2>/dev/null || fail "$name: the app stopped"
    if pgrep -f 'wificheck.cmd --json' >/dev/null; then started=1
    elif [ "$started" -eq 1 ]; then break; fi
  done
  [ "$started" -eq 1 ] || fail "$name: no automatic check started"
  [ "$i" -lt 120 ] || fail "$name: the check didn't finish"
  sleep 2; scrot "$SHOTS/$name-checked.png"
  kill -0 "$app" 2>/dev/null || fail "$name: the app stopped after the check"
  kill "$app"; wait "$app" 2>/dev/null
  rm "$SETTINGS"
  pass "$name: opens and checks by itself"
}

sudo apt-get install -y "$DEB" >/dev/null || fail "install the .deb"
pass "install the .deb"
try_app deb wificheck-app
sudo apt-get remove -y "$(dpkg-deb -f "$DEB" Package)" >/dev/null || fail "remove the .deb"
command -v wificheck-app >/dev/null && fail "remove the .deb"
pass "remove the .deb"

chmod +x "$APPIMAGE"
# The test computer has no FUSE, so the AppImage unpacks itself instead of mounting
export APPIMAGE_EXTRACT_AND_RUN=1
try_app appimage "$APPIMAGE"
