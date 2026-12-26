#!/bin/bash

# Mac and Linux part
if [ -z "$WIFICHECK_BASH" ]; then
  if ! command -v bash >/dev/null 2>&1; then echo "This check needs bash."; exit 3; fi
  WIFICHECK_BASH=1 exec bash "$0" "$@"
fi

case "$(uname -s)" in
  Darwin|Linux) ;;
  MINGW*|MSYS*|CYGWIN*)
    echo 'On Windows, please double-click the .cmd file instead.'; exit 3 ;;
  *) echo "Sorry, this system isn't supported: $(uname -s)"; exit 3 ;;
esac

# ---- Tools the check needs (built in on Mac, sometimes missing on Linux) ----
PATH="$PATH:/usr/bin:/bin:/usr/sbin:/sbin"
missing_tools() {  # each tool is run, so one that is present but blocked counts too
  curl --version >/dev/null 2>&1 || echo curl
  dig -v         >/dev/null 2>&1 || echo dig
  if [ "$(uname -s)" = "Darwin" ]; then
    echo quit | scutil              >/dev/null 2>&1 || echo scutil
    command -v route                >/dev/null 2>&1 || echo route
    command -v ipconfig             >/dev/null 2>&1 || echo ipconfig
  fi
}
install_command() {  # the command that adds the missing tools on this Linux
  if command -v apt-get >/dev/null 2>&1; then
    dns=dnsutils; apt-cache show bind9-dnsutils >/dev/null 2>&1 && dns=bind9-dnsutils
    pre="apt-get update; "; add="apt-get install -y"
  elif command -v dnf    >/dev/null 2>&1; then pre=""; add="dnf install -y"; dns=bind-utils
  elif command -v yum    >/dev/null 2>&1; then pre=""; add="yum install -y"; dns=bind-utils
  elif command -v zypper >/dev/null 2>&1; then pre=""; add="zypper --non-interactive install"; dns=bind-utils
  elif command -v pacman >/dev/null 2>&1; then pre=""; add="pacman -S --needed --noconfirm"; dns=bind
  elif command -v apk    >/dev/null 2>&1; then pre=""; add="apk add"; dns=bind-tools
  else return 1; fi
  packages=""
  for t in $(missing_tools); do
    case "$t" in curl) packages="$packages curl" ;; dig) packages="$packages $dns" ;; esac
  done
  echo "$pre$add$packages"
}
check_tools() {  # returns 0 = nothing missing now, 1 = still missing, 2 = they chose not to
  [ -z "$(missing_tools)" ] && return 0
  echo
  if [ "$(uname -s)" = "Darwin" ]; then
    echo "Something that normally comes with your Mac is missing or blocked,"
    echo "so WiFi Check can't fully work."
    todo=""
  else
    echo "This computer is missing a free tool that WiFi Check needs: $(echo $(missing_tools))"
    todo=$(install_command)
  fi
  if [ -n "$todo" ] && [ -t 0 ]; then
    echo
    echo "  1 = Install the missing tool and continue"
    echo "  2 = $1"
    echo
    echo "If you choose 1, Linux may ask for your computer password. That's normal"
    echo "here, and nothing shows while you type it. If you're not sure, choose 2."
    while :; do
      read -r -p "Type 1 or 2, then press Return: " answer || answer=2
      case "$answer" in 1) break ;; 2) return 2 ;; esac
    done
    if [ "$(id -u)" -eq 0 ]; then sh -c "$todo"
    elif command -v sudo >/dev/null 2>&1; then sudo sh -c "$todo"
    fi
    hash -r
    if [ -z "$(missing_tools)" ]; then echo; echo "Done. The missing tool is installed."; return 0; fi
    echo; echo "The missing tool couldn't be installed."
  fi
  echo
  echo "Please send this message to IT:"
  echo "  WiFi Check needs these on my computer: $(echo $(missing_tools))"
  [ -n "$todo" ] && echo "  Command to run as admin: $todo"
  return 1
}

# ---- Install / uninstall (for this user only) ----
MARKER='Check WiFi - is this network safe to use?'
PATH_NOTE='# Added by WiFi Check'
PATH_LINE='export PATH="$HOME/.local/bin:$PATH"'
BIN="$HOME/.local/bin/wificheck"
if [ "$(uname -s)" = "Darwin" ]; then ICON="$HOME/Desktop/WiFi Check.command"
else ICON="${XDG_DATA_HOME:-$HOME/.local/share}/applications/wificheck.desktop"; fi

shell_file() {
  case "${SHELL##*/}" in
    zsh)  echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash) if [ "$(uname -s)" = "Darwin" ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
  esac
}
pause_end() { if [ -t 0 ] && [ -t 1 ]; then echo; read -r -p "Press Return to finish. " _; fi; }
stop()      { echo "Not installed: $1"; pause_end; exit 1; }
is_ours()   { grep -qF "$MARKER" "$1" 2>/dev/null; }

do_install() {
  echo; echo "Installing WiFi Check..."
  if [ -e "$BIN" ] && ! is_ours "$BIN"; then stop "a different 'wificheck' already exists at $BIN"; fi
  # Check first, so nothing is installed if they cancel
  check_tools "Cancel. Don't install anything"
  case $? in
    0) ;;
    2) echo; echo "Cancelled. Nothing was installed."; pause_end; exit 1 ;;
    *) echo; echo "WiFi Check was not installed."; pause_end; exit 1 ;;
  esac
  mkdir -p "$HOME/.local/bin" || stop "couldn't create $HOME/.local/bin"
  # Write to a new file, then swap it in, so a failure never leaves half a script
  { cat "$0" > "$BIN.new" && chmod 755 "$BIN.new" && mv -f "$BIN.new" "$BIN"; } || stop "couldn't write $BIN"

  icon_ok=1
  if [ -e "$ICON" ] && ! is_ours "$ICON"; then icon_ok=0
  elif [ "$(uname -s)" = "Darwin" ]; then
    { printf '#!/bin/bash\n# %s\nexec "$HOME/.local/bin/wificheck"\n' "$MARKER" > "$ICON" && chmod 755 "$ICON"; } 2>/dev/null || icon_ok=0
  else
    { mkdir -p "${ICON%/*}" && printf '[Desktop Entry]\nType=Application\nName=WiFi Check\nComment=%s\nExec="%s"\nTerminal=true\nCategories=Network;\n' "$MARKER" "$BIN" > "$ICON"; } 2>/dev/null || icon_ok=0
  fi

  path_ok=1; new=""
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) new=" NEW"; rc=$(shell_file)
       if [ -z "$rc" ]; then path_ok=0
       elif ! grep -qF "$PATH_NOTE" "$rc" 2>/dev/null; then
         printf '\n%s\n%s\n' "$PATH_NOTE" "$PATH_LINE" >> "$rc" || path_ok=0
       fi ;;
  esac

  echo; echo "Installed. To check a Wi-Fi:"
  if [ $icon_ok -eq 1 ]; then
    if [ "$(uname -s)" = "Darwin" ]; then echo '  - double-click "WiFi Check" on your desktop'
    else echo '  - open "WiFi Check" from your apps menu'; fi
  fi
  if [ $path_ok -eq 1 ]; then echo "  - or open a$new terminal window and type: wificheck"
  else echo "  - or run: $BIN"; echo "    (add $HOME/.local/bin to your PATH to use the short name)"; fi
  [ $icon_ok -eq 0 ] && echo "The icon could not be created."
  echo; echo "To remove it later, type: wificheck --uninstall"
  pause_end; exit 0
}

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wificheck"
STATE="$STATE_DIR/networks"   # one line per router: hardware address, tab, DNS servers
forget() { rm -f "$STATE"; rmdir "$STATE_DIR" 2>/dev/null; }

do_uninstall() {
  forget
  is_ours "$ICON" && rm -f "$ICON"
  rc=$(shell_file)
  if [ -n "$rc" ] && grep -qF "$PATH_NOTE" "$rc" 2>/dev/null; then
    # Remove only our two lines. Writing back with cat keeps links and permissions.
    keep=$(mktemp) && awk -v n="$PATH_NOTE" -v l="$PATH_LINE" \
      '$0 == n {skip = 1; next} skip && $0 == l {skip = 0; next} {skip = 0; print}' "$rc" > "$keep" &&
      cat "$keep" > "$rc"
    rm -f "$keep"
  fi
  is_ours "$BIN" && rm -f "$BIN"
  echo
  if is_ours "$BIN" || is_ours "$ICON"; then echo "Some files could not be removed: $BIN, $ICON"; exit 1; fi
  echo "WiFi Check was removed."
  exit 0
}

case "$1" in
  --install)   do_install ;;
  --uninstall) do_uninstall ;;
  --forget)    forget; echo "Done. WiFi Check has forgotten the networks it remembered."; exit 0 ;;
  --home)      ;;   # handled further down
  --version)   echo "wificheck @VERSION@"; exit 0 ;;
  -*)          printf '%s\n' 'wificheck              check the network you are on' 'wificheck --home       look closer at a network you own (router and devices)' 'wificheck --forget     forget the networks it remembers' 'wificheck --install    install it for this user' 'wificheck --uninstall  remove WiFi Check' 'wificheck --version    show the version'; exit 0 ;;
  "")          case "${0##*/}" in Install*) do_install ;; esac ;;
esac

KNOWN_BAD="83.141.73.50 77.73.131.151 147.45.69.3"
SITES="aadcdn.msftauth.net login.microsoftonline.com accounts.google.com www.google.com
www.apple.com github.com www.paypal.com www.facebook.com"
HTTP_SITES="github.com www.paypal.com www.facebook.com login.microsoftonline.com"
TRIES="1 2 3"   # some bad servers only lie part of the time

case "${LC_ALL:-${LC_CTYPE:-$LANG}}" in *UTF-8*|*utf-8*|*UTF8*|*utf8*) UTF8=1 ;; *) UTF8=0 ;; esac
export LC_ALL=C
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wificheck.XXXXXX") || exit 3
trap 'rm -rf "$TMP"' EXIT
LEVEL=0         # 0 ok, 1 caution, 2 danger
FINISHED=1
LIMITED=0       # 1 when a missing tool meant skipping part of the check
CHECKS=""       # one line per row: status|label|text
FACTS=""
NOTES=""        # one line per note
TIP=""
NL='
'

RED=""; YELLOW=""; GREEN=""; GRAY=""; BOLD=""; OFF=""
ON_RED=""; ON_YELLOW=""; ON_GREEN=""
MARK_OK="[OK]"; MARK_CAUTION="[!] "; MARK_DANGER="[X] "; MARK_INFO="[-] "; SYMBOLS=0
if [ -t 1 ]; then
  RED=$'\033[31m'; YELLOW=$'\033[33m'; GREEN=$'\033[32m'; GRAY=$'\033[90m'; BOLD=$'\033[1m'; OFF=$'\033[0m'
  ON_RED=$'\033[1;37;41m'; ON_YELLOW=$'\033[30;43m'; ON_GREEN=$'\033[30;42m'
  if [ "$UTF8" -eq 1 ]; then   # a check mark and a cross, written as bytes so this file stays plain ASCII
    MARK_OK=$'\342\234\223'; MARK_CAUTION="!"; MARK_DANGER=$'\342\234\227'; MARK_INFO="-"; SYMBOLS=1
  fi
fi

check() {  # status, label, text
  case "$NL$CHECKS" in *"$NL$1|$2|$3$NL"*) return ;; esac
  CHECKS="$CHECKS$1|$2|$3$NL"
}
fact()    { FACTS="$FACTS$(printf '  %-17s %s' "$1" "$2")$NL"; }
caution() {  # label, text, what to do
  [ "$LEVEL" -lt 1 ] && LEVEL=1
  check caution "$1" "$2"
  case "$NL$NOTES" in *"$NL$3$NL"*) ;; *) NOTES="$NOTES$3$NL" ;; esac
}
danger()  { LEVEL=2; check danger "$1" "$2"; }

show_row() {  # status, label, text
  case "$1" in
    ok)      printf '  %s%s%s %-17s %s\n' "$GREEN" "$MARK_OK" "$OFF" "$2" "$3" ;;
    caution) printf '  %s%s %-17s %s%s\n' "$YELLOW" "$MARK_CAUTION" "$2" "$3" "$OFF" ;;
    danger)  printf '  %s%s %-17s %s%s\n' "$RED" "$MARK_DANGER" "$2" "$3" "$OFF" ;;
    info)    printf '  %s%s%s %-17s %s\n' "$GRAY" "$MARK_INFO" "$OFF" "$2" "$3" ;;
  esac
}
wrap() {  # text, first-line lead of four characters
  printf '%s\n' "$1" | fold -s -w 68 | sed "s/ *\$//; 1s/^/$2/; 2,\$s/^/    /"
}
have() {  # curl and dig are run, so a blocked one counts as missing
  case "$1" in
    curl) curl --version >/dev/null 2>&1 ;;
    dig)  dig -v >/dev/null 2>&1 ;;
    *)    command -v "$1" >/dev/null 2>&1 ;;
  esac
}
only_ips() { grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; }
is_bad()  { case " $KNOWN_BAD " in *" $1 "*) return 0 ;; esac; return 1; }
is_private() {
  case "$1" in
    0.*|10.*|127.*|169.254.*|192.168.*|198.18.*|198.19.*|255.*) return 0 ;;
    172.1[6-9].*|172.2[0-9].*|172.3[01].*) return 0 ;;
    100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*) return 0 ;;
  esac
  return 1
}

router_ip() {
  if [ "$(uname)" = "Darwin" ]; then
    route -n get default 2>/dev/null | awk '/gateway:/{print $2}'
  elif have ip; then
    ip -4 route show default 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "via") {print $(i + 1); exit}}'
  else
    hex=$(awk '$2 == "00000000" {print $3; exit}' /proc/net/route 2>/dev/null)
    [ -n "$hex" ] && printf '%d.%d.%d.%d\n' "0x${hex:6:2}" "0x${hex:4:2}" "0x${hex:2:2}" "0x${hex:0:2}"
  fi | only_ips
}
neighbours() {  # "address hardware-address" for devices this computer has talked to
  if [ "$(uname)" = "Darwin" ]; then
    arp -an 2>/dev/null | awk '{gsub(/[()]/, "", $2); print $2, tolower($4)}'
  elif have ip; then
    ip -4 neigh 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "lladdr") print $1, tolower($(i + 1))}'
  else
    awk 'NR > 1 {print $1, tolower($4)}' /proc/net/arp 2>/dev/null
  fi | grep -E ' [0-9a-f]+(:[0-9a-f]+){5}$' | grep -vE ' (ff:ff:ff:ff:ff:ff|0?1:0?0:5e:.*|(00?:){5}00?)$'
}
mac_of() { neighbours | awk -v ip="$1" '$1 == ip {print $2; exit}'; }

# ---- wificheck --home : a closer look at a network you own ----
port_open() {  # tries to connect for up to 2 seconds, and sends nothing
  ( exec 3<>"/dev/tcp/$1/$2" ) 2>/dev/null &
  pid=$!; n=0
  while kill -0 "$pid" 2>/dev/null; do
    n=$((n + 1))
    if [ "$n" -gt 20 ]; then kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; return 1; fi
    sleep 0.1
  done
  wait "$pid" 2>/dev/null
}
home_scan() {
  router=$(router_ip)
  echo; echo "Home network scan"; echo
  if [ -z "$router" ] || ! is_private "$router"; then
    echo "No home router was found. Connect to your own Wi-Fi, turn off any VPN,"
    echo "then try again."; pause_end; exit 3
  fi
  echo "This looks for risky features on the router ($router) and lists the devices"
  echo "on the network. Only do this on a network you own or look after. At an office,"
  echo "hotel or cafe it can break the rules or set off alarms."
  echo
  read -r -p "Is this your own network? Type yes to continue: " answer
  case "$answer" in yes|Yes|YES) ;; *) echo; echo "Stopped. Nothing was scanned."; pause_end; exit 3 ;; esac

  echo; echo "Checking the router..."; risky=0
  while IFS='|' read -r port name advice; do
    if port_open "$router" "$port"; then
      risky=$((risky + 1)); show_row caution "Port $port" "$name is on"; wrap "$advice" "    "
    fi
  done <<'PORTS'
21|FTP file sharing|Turn it off unless you use it. It sends passwords unprotected.
22|SSH remote control|Turn it off unless you set it up yourself.
23|Telnet remote control|Turn it off. It sends passwords unprotected and is often attacked.
2323|Telnet remote control|Turn it off. It sends passwords unprotected and is often attacked.
7547|Provider remote management (TR-069)|Some providers need this. Ask yours whether it's protected.
PORTS
  [ "$risky" -eq 0 ] && show_row ok "Router" "none of the risky features it looks for are on"

  echo; echo "Looking for devices, about 5 seconds..."
  base=${router%.*}; i=1
  while [ "$i" -le 254 ]; do
    ( echo > "/dev/udp/$base.$i/9" ) 2>/dev/null
    i=$((i + 1))
  done
  sleep 4
  neighbours | grep "^$base\." | sort -u -t . -k 4,4n > "$TMP/devices"
  while read -r ip mac; do
    label=""
    # The second hex digit shows a made-up "private" address, as phones use
    first=${mac%%:*}; [ ${#first} -eq 1 ] && first="0$first"
    case "$first" in ?[26ae]) label="private address, often a phone or laptop" ;; esac
    [ "$ip" = "$router" ] && label="your router"
    printf '  %-16s %-18s %s\n' "$ip" "$mac" "$label"
  done < "$TMP/devices"
  echo; echo "Devices found: $(grep -c . "$TMP/devices"). This can include this computer. Sleeping devices may be missing."
  echo
  echo "What to do:"
  [ "$risky" -gt 0 ] && echo "  - Turn off the features listed above in the router's settings, or ask your provider."
  echo "  - Compare the list with your phones, computers, TVs and cameras."
  echo "  - If something isn't yours, change the Wi-Fi password and reconnect your devices."
  pause_end
  [ "$risky" -gt 0 ] && exit 1
  exit 0
}
[ "$1" = "--home" ] && home_scan

echo
echo "Checking this network. This takes about 10 to 30 seconds..."

if ! have curl; then
  echo; echo "COULD NOT CHECK"
  check_tools "Not now" || { pause_end; exit 3; }
fi

# ---- This computer's network settings ----
if [ "$(uname)" = "Darwin" ]; then
  DNS=$(scutil --dns | awk '/nameserver\[/{print $3}' | awk '!seen[$0]++')
  IFACE=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  SECURITY=$(ipconfig getsummary "$IFACE" 2>/dev/null | awk -F' : ' '/^ *Security/{print $2; exit}')
  PROXY=$(scutil --proxy | grep -E '(HTTPEnable|HTTPSEnable|SOCKSEnable|ProxyAutoConfigEnable) : 1')
else
  DNS=$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | awk '!seen[$0]++')
  case "$DNS" in
    127.*) if have resolvectl; then
             REAL=$(resolvectl dns 2>/dev/null | sed 's/^[^:]*://' | tr ' ' '\n' |
                    sed 's/#.*//' | grep -E '[.:]' | awk '!seen[$0]++')
             [ -n "$REAL" ] && DNS=$REAL
           fi ;;
  esac
  SECURITY=""
  if have nmcli; then
    LINE=$(nmcli -t -f ACTIVE,SECURITY dev wifi 2>/dev/null | grep '^yes:' | head -1)
    [ -n "$LINE" ] && SECURITY=${LINE#yes:} && [ -z "$SECURITY" ] && SECURITY=OPEN
  fi
  PROXY="${https_proxy:-}${HTTPS_PROXY:-}${http_proxy:-}"
fi
OWN_DNS=$(printf '%s\n' $DNS | sed 's/%.*//' | sort -u)
[ $# -gt 0 ] && DNS=$(printf '%s\n' $DNS "$@" | awk '!seen[$0]++')

case "$(echo "$SECURITY" | tr '[:lower:]' '[:upper:]')" in
  "")            check info "Wi-Fi" "security type not visible" ;;
  *WPA*|*OWE*)   check ok "Wi-Fi" "encrypted ($SECURITY)" ;;
  *WEP*)         caution "Wi-Fi" "old, broken security ($SECURITY)" "This Wi-Fi has weak protection. Use a phone hotspot for work or banking." ;;
  *NONE*|*OPEN*) caution "Wi-Fi" "open, with no password" "This is an open Wi-Fi, so people nearby may be able to listen in. Use a phone hotspot or the company VPN for work or banking." ;;
  *)             check info "Wi-Fi" "security: $SECURITY" ;;
esac

# Nobody can detect silent listening, so say how exposed this Wi-Fi is to it
case "$(echo "$SECURITY" | tr '[:lower:]' '[:upper:]')" in
  "")                      ;;
  *802.1X*|*EAP*|*ENT*)    check info "Listening risk" "low, each person has their own key" ;;
  *WPA2*|*WPA1*|*WPA_*|WPA) check info "Listening risk" "medium, people with the password may capture traffic" ;;
  *WPA3*|*OWE*|*SAE*)      check info "Listening risk" "low" ;;
  *WEP*|*NONE*|*OPEN*)     check info "Listening risk" "high, anyone nearby may capture traffic" ;;
esac

if [ -n "$PROXY" ]; then
  caution "Proxy" "web traffic goes through one" "Your computer uses a proxy. That's fine if your company or VPN set it up. If you're not sure, ask IT."
fi

# ---- Login page, or no internet? ----
PORTAL=offline
CODE=$(curl -s --noproxy '*' -m 6 -o /dev/null -w '%{http_code}' http://connectivitycheck.gstatic.com/generate_204)
if [ "$CODE" = "204" ]; then
  PORTAL=open
else
  BODY=$(curl -s --noproxy '*' -m 6 http://captive.apple.com/hotspot-detect.html)
  case "$BODY" in
    *Success*) PORTAL=open ;;
    *) if [ -n "$BODY" ] || { [ -n "$CODE" ] && [ "$CODE" != "000" ]; }; then PORTAL=login; fi ;;
  esac
fi

ROUTER=$(router_ip)
ROUTER_MAC=$(mac_of "$ROUTER")   # compared again at the end

# ---- Known-bad DNS servers ----
for s in $DNS; do
  is_bad "$s" && { danger "DNS server" "known to be malicious"; fact "Malicious DNS" "$s"; }
done
fact "DNS servers" "$(echo $DNS)"

# ---- Where does this network send well-known sites? ----
# +noedns matters: some malicious servers send broken replies without it
ask() { dig +noedns +short +time=2 +tries=1 "@$1" "$2" A 2>/dev/null | only_ips; }

lookup_server() {  # one server, all sites
  dig +noedns +time=2 +tries=2 "@$1" www.google.com A >/dev/null 2>&1 || return
  : > "$TMP/alive.$2"
  for h in $SITES; do
    for n in $TRIES; do ask "$1" "$h" | sed "s/^/$h /"; done
  done
}
lookup_system() {  # the way this computer's own programs do it
  for h in $SITES; do
    if have getent; then
      getent ahostsv4 "$h" | awk '{print $1}'
    elif have dscacheutil; then
      dscacheutil -q host -a name "$h" | awk '/^ip_address:/{print $2}'
    fi | only_ips | sed "s/^/$h /"
  done
}

lookup_system > "$TMP/dns.system" &
if have dig; then
  i=0
  for s in $DNS; do i=$((i + 1)); lookup_server "$s" "$i" > "$TMP/dns.$i" & done
  wait
  i=0
  for s in $DNS; do
    i=$((i + 1))
    if [ ! -e "$TMP/alive.$i" ]; then
      fact "DNS server" "$s didn't answer directly"
    elif [ ! -s "$TMP/dns.$i" ]; then
      FINISHED=0
      fact "DNS server" "$s gave no readable answers"
    fi
  done
else
  LIMITED=1
  check info "DNS servers" "not tested one by one, because 'dig' is missing"
fi
wait
sort -u "$TMP"/dns.* > "$TMP/pairs"

# ---- Is the real site at that address? (certificate test) ----
test_cert() {
  # -v prints who issued the certificate, which is used further down
  info=$(curl -sv --noproxy '*' --connect-timeout 5 -m 8 -o /dev/null --resolve "$1:443:$2" "https://$1/" 2>&1)
  case $? in
    0)     echo "ok $1 $2"
           echo "$info" | sed -n 's/^\*  *issuer: */, /p' | head -1 |
             sed 's/.*[;,] *O *= *//; s/[;,].*//' | sed "s/^/$1|/" > "$TMP/issuer.$3" ;;
    51|60) echo "badcert $1 $2" ;;
    77)    echo "nostore $1 $2" ;;
    *)     echo "noconnect $1 $2" ;;
  esac
}
i=0
while read -r h ip; do
  i=$((i + 1))
  test_cert "$h" "$ip" "$i" > "$TMP/cert.$i" </dev/null &
  [ $((i % 20)) -eq 0 ] && wait
done < "$TMP/pairs"
wait
cat "$TMP"/cert.* > "$TMP/results" 2>/dev/null

GOOD=$(grep -c '^ok ' "$TMP/results")
FAKE=""
BLOCKED=""
while read -r status h ip; do
  if is_bad "$ip"; then
    FAKE="$FAKE $h"
    danger "Websites" "some lead to a fake server"; fact "Fake server" "$h -> $ip (known)"
  elif is_private "$ip"; then
    BLOCKED="$BLOCKED $h"
  elif [ "$status" = "badcert" ] && [ "$PORTAL" != "login" ]; then
    FAKE="$FAKE $h"
    danger "Websites" "some lead to a server that isn't real"; fact "Bad certificate" "$h -> $ip"
  fi
done < "$TMP/results"

if [ -n "$BLOCKED" ]; then
  fact "Private address" "$(printf '%s\n' $BLOCKED | sort -u | tr '\n' ' ')"
  caution "Websites" "some point to a private address" "Some websites are blocked or redirected here. Ask IT before signing in to anything."
fi
if [ "$GOOD" -gt 0 ]; then
  [ -z "$FAKE" ] && check ok "Websites" "lead to the real servers ($GOOD addresses tested)"
else
  FINISHED=0
  check info "Websites" "none could be confirmed"
fi

# ---- Is something opening secure traffic with a certificate this computer trusts? ----
# Unrelated companies use different issuers, so one issuer for all of them is odd
cat "$TMP"/issuer.* 2>/dev/null | sort -u > "$TMP/issuers"
if [ "$(cut -d'|' -f1 "$TMP/issuers" | sort -u | grep -c .)" -ge 5 ]; then
  if [ "$(cut -d'|' -f2 "$TMP/issuers" | sort -u | grep -c .)" -eq 1 ]; then
    caution "Secure traffic" "inspected by $(cut -d'|' -f2 "$TMP/issuers" | head -1)" "Something is opening your secure traffic. Some antivirus and work computers do this. If you're not sure, don't sign in to anything and ask IT."
  else
    check ok "Secure traffic" "no sign of inspection"
  fi
fi

# ---- Does the network keep people on insecure pages? (HTTPS downgrade) ----
if [ "$PORTAL" = "open" ]; then
  SECURE=0; DOWN=""
  for h in $HTTP_SITES; do
    case "$(curl -s --noproxy '*' -m 8 -o /dev/null -w '%{http_code} %{redirect_url}' "http://$h/")" in
      30?" https://"*)       SECURE=$((SECURE + 1)) ;;
      2??*|30?" http://"*)   DOWN="$DOWN $h" ;;
    esac
  done
  case "$(echo $DOWN | wc -w | tr -d ' ')" in
    0) [ "$SECURE" -gt 0 ] && check ok "Secure pages" "sites switch to https ($SECURE tested)" ;;
    1) caution "Secure pages" "one site stayed on an insecure page" "A website may be blocked or altered here. Check for https:// in the address before you sign in." ;;
    *) danger "Secure pages" "several sites are kept on insecure pages" ;;
  esac
  [ -n "$DOWN" ] && fact "Insecure pages" "$(echo $DOWN)"
fi

# ---- This computer's own firewall (a tip, since it isn't about the network) ----
if [ "$(uname)" = "Darwin" ]; then
  case "$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null)" in
    *"State = 0"*) fact "Firewall" "off"
                   TIP="Your Mac's firewall is off. Turn it on in System Settings > Network > Firewall." ;;
    *"State = "*)  check ok "Firewall" "on" ;;
  esac
elif grep -qs '^ENABLED=yes' /etc/ufw/ufw.conf || { have systemctl && systemctl is-active --quiet firewalld; }; then
  check ok "Firewall" "on"
else
  check info "Firewall" "couldn't confirm it's on"
fi

# ---- Does DNS make up answers? ----
if have dig && [ "$PORTAL" != "login" ]; then
  MADE_UP="zz$RANDOM$RANDOM$RANDOM$RANDOM-check.com"
  for s in $DNS; do
    for n in $TRIES; do
      if [ -n "$(ask "$s" "$MADE_UP")" ]; then
        fact "Made-up answers" "from DNS server $s"
        caution "DNS answers" "made up for sites that don't exist" "This network changes some website lookups. Use a phone hotspot for work or banking."
        break
      fi
    done
  done
fi

# ---- Is another device posing as the router? (ARP spoofing) ----
ROUTER_MAC2=$(mac_of "$ROUTER")
if [ -z "$ROUTER" ] || [ -z "$ROUTER_MAC2" ]; then
  check info "Router" "not checked, its address isn't visible"
else
  ARP_NOTE="Another device may be posing as the router and reading traffic. Use a phone hotspot for work or banking, and tell IT."
  TWINS=$(neighbours | awk -v ip="$ROUTER" -v mac="$ROUTER_MAC2" '$2 == mac && $1 != ip {print $1}' | sort -u)
  if [ -n "$TWINS" ]; then
    caution "Router" "shares its address with another device (some do)" "$ARP_NOTE"
    fact "Router" "$ROUTER ($ROUTER_MAC2), same address as $(echo $TWINS)"
  elif [ -n "$ROUTER_MAC" ] && [ "$ROUTER_MAC" != "$ROUTER_MAC2" ]; then
    caution "Router" "changed its address during the check" "$ARP_NOTE"
    fact "Router" "$ROUTER changed from $ROUTER_MAC to $ROUTER_MAC2"
  else
    check ok "Router" "no sign of a fake one"
  fi
fi

[ "$PORTAL" != "open" ] && FINISHED=0

# ---- Has this router's DNS changed since last time? ----
if [ -n "$ROUTER_MAC2" ] && [ -n "$OWN_DNS" ]; then
  KNOWN=$(awk -F'\t' -v m="$ROUTER_MAC2" '$1 == m {print $2; exit}' "$STATE" 2>/dev/null)
  if [ -n "$KNOWN" ]; then
    ADDED=""
    for s in $OWN_DNS; do case " $KNOWN " in *" $s "*) ;; *) ADDED="$ADDED $s" ;; esac; done
    if [ -n "$ADDED" ]; then
      fact "New DNS" "$(echo $ADDED)"
      fact "Previous DNS" "$KNOWN"
      caution "DNS settings" "changed since last time" "This Wi-Fi's settings changed since your last check. That's normal if you turned a VPN on or off, or someone updated the router. If nobody expected it, use a phone hotspot and tell IT. If it was expected, run: wificheck --forget"
    else
      check ok "DNS settings" "same as last time"
    fi
  elif [ "$LEVEL" -lt 2 ] && [ "$FINISHED" -eq 1 ]; then
    if mkdir -p "$STATE_DIR" 2>/dev/null &&
       printf '%s\t%s\n' "$ROUTER_MAC2" "$(echo $OWN_DNS)" >> "$STATE" 2>/dev/null; then
      check info "DNS settings" "first visit, saved to compare next time"
    fi
  fi
fi

# ---- Result ----
banner() {  # color, text, symbol
  title="$2"; width=54
  [ "$SYMBOLS" -eq 1 ] && [ -n "$3" ] && { title="$3  $2"; width=56; }   # the symbol is 3 bytes but 1 column wide
  printf '\n%s%56s%s\n%s  %-*s%s\n%s%56s%s\n\n' "$1" "" "$OFF" "$1" "$width" "$title" "$OFF" "$1" "" "$OFF"
}
heading() { echo "$BOLD$1$OFF"; }
show_notes() { printf '%s' "$NOTES" | while read -r line; do wrap "$line" "  - "; done; }

if [ "$LEVEL" -eq 2 ]; then
  RC=2
  banner "$ON_RED" "DO NOT USE THIS WI-FI" "$MARK_DANGER"
  heading "What to do"
  echo "  1. Disconnect now. Use your phone's hotspot instead."
  echo "  2. Don't sign in to anything here."
  echo "  3. Tell IT and send them a photo of this window."
  echo "  4. If you clicked past a security warning here, tell IT that too."
elif [ "$FINISHED" -eq 0 ]; then
  RC=3
  banner "$ON_YELLOW" "COULD NOT CHECK"
  heading "What to do"
  if [ "$PORTAL" = "login" ]; then
    echo "  1. This Wi-Fi has a login page. Open your browser and finish it."
    echo "     Don't use your work or email password there."
    echo "  2. Then run this check again."
  else
    echo "  1. Make sure you're connected, then run this check again."
    echo "  2. If it still fails, use your phone's hotspot for work or banking."
  fi
  [ -n "$NOTES" ] && { echo; echo "Also:"; show_notes; }
elif [ "$LEVEL" -eq 1 ]; then
  RC=1
  banner "$ON_YELLOW" "CAUTION"
  heading "What to do"; show_notes
else
  RC=0
  if [ "$LIMITED" -eq 1 ]; then banner "$ON_YELLOW" "PARTLY CHECKED - NO PROBLEMS SO FAR"
  else banner "$ON_GREEN" "OK - NO PROBLEMS FOUND" "$MARK_OK"; fi
  if [ "$LIMITED" -eq 1 ]; then
    echo "Use a phone hotspot for work or banking until the full check can run."
  else
    echo "You can use this Wi-Fi. Never click past a security warning, on any Wi-Fi."
  fi
fi

if [ -n "$CHECKS" ]; then
  echo; heading "Checks"
  for wanted in danger caution ok info; do   # problems first
    printf '%s' "$CHECKS" | while IFS='|' read -r status label text; do
      [ "$status" = "$wanted" ] && show_row "$status" "$label" "$text"
    done
  done
fi
if [ -n "$TIP" ] && [ "$LEVEL" -lt 2 ]; then
  echo; heading "Tip"; wrap "$TIP" "  $YELLOW!$OFF "
fi
if [ -n "$FACTS" ]; then echo; heading "Details for IT"; printf '%s' "$FACTS"; fi
echo
echo "${GRAY}This catches common problems. It can't prove that a network is safe.$OFF"
echo
[ "$LIMITED" -eq 1 ] && [ "$LEVEL" -lt 2 ] && check_tools "Not now" && echo "Now run WiFi Check again."
pause_end
exit $RC
