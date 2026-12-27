#!/bin/bash

# Mac and Linux part
if [ -z "$WIFICHECK_BASH" ]; then
  if ! command -v bash >/dev/null 2>&1; then echo "This check needs bash."; exit 3; fi
  WIFICHECK_BASH=1 exec bash "$0" "$@"
fi

# ---- Messages ----
# @MESSAGES@ The build puts the text from locales/*.json here

t() {  # message key, then placeholder names and values
  local name="M_${1/./_}" text
  text=${!name}; shift
  while [ $# -gt 1 ]; do text=${text//"{$1}"/"$2"}; shift 2; done
  printf '%s' "$text"
}
say() { t "$@"; echo; }

# WIFICHECK_LANG wins over the system language. A message without a translation stays in English
load_messages en
system_lang="${LC_ALL:-${LC_MESSAGES:-$LANG}}"
case "${LC_ALL:-${LC_CTYPE:-$LANG}}" in *UTF-8*|*utf-8*|*UTF8*|*utf8*) UTF8=1 ;; *) UTF8=0; system_lang="" ;; esac
lang=$(printf '%s' "${WIFICHECK_LANG:-$system_lang}" | sed 's/[.@].*//' | tr 'A-Z_' 'a-z-')
load_messages "${lang%%-*}"
load_messages "$lang"

columns() {  # sets COLUMNS_USED to the width of a text. In UTF-8, bytes 200-277 (octal) continue a character
  local LC_ALL=C bare
  bare=${1//[$'\200'-$'\277']/}
  COLUMNS_USED=${#bare}
}
pad() {  # text, width
  columns "$1"
  local gap=$(($2 - COLUMNS_USED))
  [ "$gap" -gt 0 ] || gap=0
  printf '%s%*s' "$1" "$gap" ""
}
wrap() {  # text, lead for the first line, lead for the other lines
  local line="" lead="$2" width word words
  columns "${3-    }"; width=$((72 - COLUMNS_USED))
  read -r -a words <<< "$1"
  for word in "${words[@]}"; do
    columns "$line$word"
    if [ -n "$line" ] && [ "$COLUMNS_USED" -gt "$width" ]; then
      printf '%s%s\n' "$lead" "${line% }"; line=""; lead="${3-    }"
    fi
    line="$line$word "
  done
  printf '%s%s\n' "$lead" "${line% }"
}
step() { wrap "$(t "$2")" "  $1. " "     "; }   # number, message key

case "$(uname -s)" in
  Darwin|Linux) ;;
  MINGW*|MSYS*|CYGWIN*)
    say start.useCmdFile; exit 3 ;;
  *) say start.unsupported system "$(uname -s)"; exit 3 ;;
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
check_tools() {  # message key for choice 2. Returns 0 = nothing missing now, 1 = still missing, 2 = they chose not to
  [ -z "$(missing_tools)" ] && return 0
  echo
  if [ "$(uname -s)" = "Darwin" ]; then
    wrap "$(t missing.mac)" "" ""
    todo=""
  else
    wrap "$(t missing.linux tools "$(echo $(missing_tools))")" "" ""
    todo=$(install_command)
  fi
  if [ -n "$todo" ] && [ -t 0 ]; then
    echo
    echo "  1 = $(t missing.installTool)"
    echo "  2 = $(t "$1")"
    echo
    wrap "$(t missing.password)" "" ""
    while :; do
      read -r -p "$(t missing.choose) " answer || answer=2
      case "$answer" in 1) break ;; 2) return 2 ;; esac
    done
    if [ "$(id -u)" -eq 0 ]; then sh -c "$todo"
    elif command -v sudo >/dev/null 2>&1; then sudo sh -c "$todo"
    fi
    hash -r
    if [ -z "$(missing_tools)" ]; then echo; say missing.done; return 0; fi
    echo; say missing.failed
  fi
  echo
  say missing.tellIt
  echo "  $(t missing.needs) $(echo $(missing_tools))"
  [ -n "$todo" ] && echo "  $(t missing.adminCommand command "$todo")"
  return 1
}

# ---- Install / uninstall (for this user only) ----
# The marker shows which files are ours, so it stays the same in every language
MARKER='Check WiFi - is this network safe to use?'
PATH_NOTE='# Added by WifiCheck'
PATH_LINE='export PATH="$HOME/.local/bin:$PATH"'
BIN="$HOME/.local/bin/wificheck"
if [ "$(uname -s)" = "Darwin" ]; then ICON="$HOME/Desktop/WifiCheck terminal.command"
else ICON="${XDG_DATA_HOME:-$HOME/.local/share}/applications/wificheck.desktop"; fi

shell_file() {
  case "${SHELL##*/}" in
    zsh)  echo "${ZDOTDIR:-$HOME}/.zshrc" ;;
    bash) if [ "$(uname -s)" = "Darwin" ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
  esac
}
pause_end() { if [ -t 0 ] && [ -t 1 ]; then echo; read -r -p "$(t start.pressReturn) " _; fi; }
stop()      { say install.failed reason "$(t "$1" path "$2")"; pause_end; exit 1; }
is_ours()   { grep -qF "$MARKER" "$1" 2>/dev/null; }

do_install() {
  echo; say install.start
  if [ -e "$BIN" ] && ! is_ours "$BIN"; then stop install.otherFile "$BIN"; fi
  # Check first, so nothing is installed if they cancel
  check_tools missing.cancelInstall
  case $? in
    0) ;;
    2) echo; say install.cancelled; pause_end; exit 1 ;;
    *) echo; say install.notInstalled; pause_end; exit 1 ;;
  esac
  mkdir -p "$HOME/.local/bin" || stop install.cannotWrite "$HOME/.local/bin"
  # Write to a new file, then swap it in, so a failure never leaves half a script
  { cat "$0" > "$BIN.new" && chmod 755 "$BIN.new" && mv -f "$BIN.new" "$BIN"; } || stop install.cannotWrite "$BIN"

  icon_ok=1
  if [ -e "$ICON" ] && ! is_ours "$ICON"; then icon_ok=0
  elif [ "$(uname -s)" = "Darwin" ]; then
    { printf '#!/bin/bash\n# %s\nexec "$HOME/.local/bin/wificheck"\n' "$MARKER" > "$ICON" && chmod 755 "$ICON"; } 2>/dev/null || icon_ok=0
  else
    { mkdir -p "${ICON%/*}" && printf '[Desktop Entry]\nType=Application\nName=WifiCheck terminal\nComment=%s\nExec="%s"\nTerminal=true\nCategories=Network;\n' "$MARKER" "$BIN" > "$ICON"; } 2>/dev/null || icon_ok=0
  fi

  path_ok=1; open_terminal=install.terminal
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) open_terminal=install.newTerminal; rc=$(shell_file)
       if [ -z "$rc" ]; then path_ok=0
       elif ! grep -qF "$PATH_NOTE" "$rc" 2>/dev/null; then
         printf '\n%s\n%s\n' "$PATH_NOTE" "$PATH_LINE" >> "$rc" || path_ok=0
       fi ;;
  esac

  echo; say install.done
  if [ $icon_ok -eq 1 ]; then
    if [ "$(uname -s)" = "Darwin" ]; then echo "  - $(t install.desktop)"
    else echo "  - $(t install.appsMenu)"; fi
  fi
  if [ $path_ok -eq 1 ]; then echo "  - $(t $open_terminal command wificheck)"
  else echo "  - $(t install.runFile path "$BIN")"; echo "    $(t install.addToPath folder "$HOME/.local/bin")"; fi
  [ $icon_ok -eq 0 ] && say install.noIcon
  echo; say install.howToRemove command "wificheck --uninstall"
  pause_end; exit 0
}

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/wificheck"
STATE="$STATE_DIR/networks"   # one line per router: hardware address, tab, DNS servers
LAST="$STATE_DIR/last"        # what the last check offered to mark: router, finding, details, text
NAMES="$STATE_DIR/names"      # one line per Wi-Fi name: name, protection (0 none, 1 WEP, 2 WPA), routers
IPV6="$STATE_DIR/ipv6"        # one line per router: hardware address, then those of the IPv6 routers seen with it
MARKED="$STATE_DIR/marked"    # what the user marked: safe or ignored, then the same four columns
forget() { rm -f "$STATE" "$NAMES" "$NAMES.new" "$IPV6" "$IPV6.new" "$LAST" "$MARKED" "$MARKED.new"; rmdir "$STATE_DIR" 2>/dev/null; }

row_number() {  # file, number. Prints that row, or fails
  case "$2" in
    */finding.*)   # router/finding, which the app uses because numbers change with every check
      awk -F'\t' -v id="$2" '$1 "/" $2 == id {print; found = 1; exit} END {exit !found}' "$1" 2>/dev/null
      return ;;
    ""|*[!0-9]*) return 1 ;;
  esac
  awk -v n="$2" 'NR == n + 0 {print; found = 1} END {exit !found}' "$1" 2>/dev/null
}
mark_item() {  # safe or ignored, number from the last check
  local row router finding details text old
  row=$(row_number "$LAST" "$2") || { say mark.noItem; exit 1; }
  IFS=$'\t' read -r router finding details text <<< "$row"
  {
    # Replace an earlier mark for the same item
    if [ -e "$MARKED" ]; then
      while IFS= read -r old; do
        case "$old" in *$'\t'"$router"$'\t'"$finding"$'\t'"$details"$'\t'*) ;; *) printf '%s\n' "$old" ;; esac
      done < "$MARKED"
    fi
    printf '%s\t%s\n' "$1" "$row"
  } > "$MARKED.new" 2>/dev/null && mv -f "$MARKED.new" "$MARKED" || { say mark.failed path "$MARKED"; exit 1; }
  if [ "$1" = safe ]; then say mark.savedSafe item "$text"; else say mark.savedIgnored item "$text"; fi
  say mark.undo command "wificheck --unmark $(grep -c . "$MARKED")"
  exit 0
}
list_marks() {
  [ -s "$MARKED" ] || { say mark.none; exit 0; }
  local n=0 tag router finding details text
  while IFS=$'\t' read -r tag router finding details text; do
    n=$((n + 1))
    if [ "$tag" = safe ]; then tag=$(t mark.safe); else tag=$(t mark.ignored); fi
    echo "  $n. $(t mark.listed item "$text" tag "$tag" router "$router")"
  done < "$MARKED"
  exit 0
}
unmark_item() {  # number from the list, router/finding (from the app), or all
  if [ "$1" = all ]; then rm -f "$MARKED"
  elif case "$1" in */finding.*) ;; *) false ;; esac; then
    [ -e "$MARKED" ] || { say mark.removed; exit 0; }
    awk -F'\t' -v id="$1" '$2 "/" $3 != id' "$MARKED" > "$MARKED.new" && mv -f "$MARKED.new" "$MARKED" || { say mark.failed path "$MARKED"; exit 1; }
  else
    row_number "$MARKED" "$1" >/dev/null || { say mark.noMark command "wificheck --marked"; exit 1; }
    awk -v n="$1" 'NR != n + 0' "$MARKED" > "$MARKED.new" && mv -f "$MARKED.new" "$MARKED" || { say mark.failed path "$MARKED"; exit 1; }
  fi
  say mark.removed; exit 0
}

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
  if is_ours "$BIN" || is_ours "$ICON"; then say install.removeFailed items "$BIN, $ICON"; exit 1; fi
  say install.removed
  exit 0
}

JSON=0
help_line() { printf '%-23s%s\n' "$1" "$(t "$2")"; }
case "$1" in
  --install)   do_install ;;
  --uninstall) do_uninstall ;;
  --forget)    forget; say start.forgotten; exit 0 ;;
  --safe)      mark_item safe "$2" ;;
  --ignore)    mark_item ignored "$2" ;;
  --marked)    list_marks ;;
  --unmark)    unmark_item "$2" ;;
  --home)      ;;   # handled further down
  --json)      JSON=1; shift; exec 3>&1 >/dev/null ;;   # hides the normal text, and fd 3 gets the JSON
  --version)   echo "wificheck @VERSION@"; exit 0 ;;
  --about)
    echo "wificheck @VERSION@"; say about.tagline; echo
    echo "  $(pad "$(t about.author)" 17) Nikko Mesina"
    echo "  $(pad "GitHub" 17) https://github.com/rocketbean"
    echo "  $(pad "LinkedIn" 17) https://www.linkedin.com/in/castmonkeys/"
    echo "  $(pad "$(t about.source)" 17) https://github.com/rocketbean/wificheck"
    exit 0 ;;
  -*)
    help_line "wificheck" help.check
    help_line "wificheck --home" help.home
    help_line "wificheck --safe 1" help.safe
    help_line "wificheck --ignore 1" help.ignore
    help_line "wificheck --marked" help.marked
    help_line "wificheck --unmark 1" help.unmark
    help_line "wificheck --forget" help.forget
    help_line "wificheck --json" help.json
    help_line "wificheck --install" help.install
    help_line "wificheck --uninstall" help.uninstall
    help_line "wificheck --version" help.version
    help_line "wificheck --about" help.about
    exit 0 ;;
  "")          case "${0##*/}" in Install*) do_install ;; esac ;;
esac

KNOWN_BAD="83.141.73.50 77.73.131.151 147.45.69.3"
SITES="aadcdn.msftauth.net login.microsoftonline.com accounts.google.com www.google.com
www.apple.com github.com www.paypal.com www.facebook.com"
HTTP_SITES="github.com www.paypal.com www.facebook.com login.microsoftonline.com"
TRIES="1 2 3"   # some bad servers only lie part of the time

export LC_ALL=C
TMP=$(mktemp -d "${TMPDIR:-/tmp}/wificheck.XXXXXX") || exit 3
trap 'rm -rf "$TMP"' EXIT
LEVEL=0         # 0 ok, 1 caution, 2 danger
FINISHED=1
LIMITED=0       # 1 when a missing tool meant skipping part of the check
CHECKS=""       # one line per row: status|finding key|label|text
DETAILS=""      # what a mark must match exactly, one line each: finding key|value
FACTS=""
FACT_ROWS=""    # the same facts as label|text, for --json
JSON_CHECKS=""
ROUTER_MAC2=""
NOTES=""        # one line per note
TIP=""
MEANINGS=""     # one line per explanation
SUSPECTS=""     # addresses worth looking up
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

check() {  # status, label key, finding key, then placeholder names and values
  local status="$1" label row
  label=$(t "$2"); shift 2
  row="$status|$1|$label|$(t "$@")"
  case "$NL$CHECKS" in *"$NL$row$NL"*) return ;; esac
  CHECKS="$CHECKS$row$NL"
}
fact() {  # label key, text
  local label; label=$(t "$1")
  FACTS="$FACTS  $(pad "$label" 17) $2$NL"
  FACT_ROWS="$FACT_ROWS$label|$2$NL"
}
caution() {  # label key, finding key, then placeholder names and values
  [ "$LEVEL" -lt 1 ] && LEVEL=1
  check caution "$@"
}
advise()  {  # advice key, then placeholder names and values
  local note; note=$(t "$@")
  case "$NL$NOTES" in *"$NL$note$NL"*) ;; *) NOTES="$NOTES$note$NL" ;; esac
}
detail()  { DETAILS="$DETAILS$1|$2$NL"; }   # finding key, value
danger()  { LEVEL=2; check danger "$@"; }
explain() {  # message key
  local text; text=$(t "$1")
  case "$NL$MEANINGS" in *"$NL$text$NL"*) ;; *) MEANINGS="$MEANINGS$text$NL" ;; esac
}
suspect() {  # address. Private ones belong to this network, so a registry can't say who owns them
  printf '%s\n' "$1" | only_ips >/dev/null || return 0
  is_private "$1" && return 0
  case " $SUSPECTS " in *" $1 "*) ;; *) SUSPECTS="$SUSPECTS $1" ;; esac
}

show_row() {  # status, label, text
  local label; label=$(pad "$2" 17)
  case "$1" in
    ok)      printf '  %s%s%s %s %s\n' "$GREEN" "$MARK_OK" "$OFF" "$label" "$3" ;;
    caution) printf '  %s%s %s %s%s\n' "$YELLOW" "$MARK_CAUTION" "$label" "$3" "$OFF" ;;
    danger)  printf '  %s%s %s %s%s\n' "$RED" "$MARK_DANGER" "$label" "$3" "$OFF" ;;
    info)    printf '  %s%s%s %s %s\n' "$GRAY" "$MARK_INFO" "$OFF" "$label" "$3" ;;
  esac
}
json_text() {
  local text=${1//\\/\\\\}
  text=${text//\"/\\\"}
  printf '"%s"' "$(printf '%s' "$text" | tr -d '\000-\037\177')"
}
json_list() {  # one item per line
  printf '%s' "$1" | while IFS= read -r item || [ -n "$item" ]; do json_text "$item"; printf ,; done | sed 's/,$//'
}
print_json() {  # result: ok, partly, caution, danger or unknown. Then the reason for unknown
  local facts
  facts=$(printf '%s' "$FACT_ROWS" | while IFS='|' read -r label text; do
    printf '{"label":%s,"text":%s},' "$(json_text "$label")" "$(json_text "$text")"; done)
  printf '{"version":"@VERSION@","result":"%s","reason":"%s","router":%s,"checks":[%s],"facts":[%s],"advice":[%s],"meanings":[%s],"tip":%s,"suspects":[%s]}\n' \
    "$1" "$2" "$(json_text "$ROUTER_MAC2")" "${JSON_CHECKS%,}" "${facts%,}" "$(json_list "$NOTES")" "$(json_list "$MEANINGS")" \
    "$(json_text "$TIP")" "$(json_list "$(for item in $SUSPECTS; do echo "$item"; done)")" >&3
}
have() {  # curl and dig are run, so a blocked one counts as missing
  case "$1" in
    curl) curl --version >/dev/null 2>&1 ;;
    dig)  dig -v >/dev/null 2>&1 ;;
    *)    command -v "$1" >/dev/null 2>&1 ;;
  esac
}
only_ips() { grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; }
only_ip6s() { grep -iE '^[0-9a-f:.]*:[0-9a-f:.]*$' | grep -viE '^::ffff:'; }   # not IPv4 addresses in IPv6 form
is_bad()  { case " $KNOWN_BAD " in *" $1 "*) return 0 ;; esac; return 1; }
is_private() {
  case "$1" in
    0.*|10.*|127.*|169.254.*|192.168.*|198.18.*|198.19.*|255.*) return 0 ;;
    172.1[6-9].*|172.2[0-9].*|172.3[01].*) return 0 ;;
    ::|::1|[fF][cCdD]*:*|[fF][eE][89abAB]*:*) return 0 ;;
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
ipv6_routers() {  # hardware addresses of the IPv6 routers on this network's own connection, or "unknown"
  if [ "$(uname)" = "Darwin" ]; then
    ndp -rn 2>/dev/null | awk -v dev="if=$1," '$2 == dev {print $1}' > "$TMP/routers6"
    ndp -an 2>/dev/null | awk '{print $1, tolower($2)}' > "$TMP/neighbours6"
  else
    ip -6 route show default 2>/dev/null | awk -v dev="$1" '{
      via = ""; on = ""
      for (i = 1; i < NF; i++) { if ($i == "via") via = $(i + 1); if ($i == "dev") on = $(i + 1) }
      if (via ~ /:/ && on == dev) print via}' > "$TMP/routers6"
    ip -6 neigh 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "lladdr") print $1, tolower($(i + 1))}' > "$TMP/neighbours6"
  fi
  while read -r address; do
    mac=$(awk -v ip="$address" '$1 == ip && $2 ~ /^[0-9a-f]+(:[0-9a-f]+)+$/ {print $2; exit}' "$TMP/neighbours6")
    echo "${mac:-unknown}"
  done < "$TMP/routers6" | sort -u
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
  echo; say home.title; echo
  if [ -z "$router" ] || ! is_private "$router"; then
    wrap "$(t home.noRouter)" "" ""; pause_end; exit 3
  fi
  wrap "$(t home.warning router "$router")" "" ""
  echo
  yes=$(t home.yes)
  read -r -p "$(t home.confirm yes "$yes"): " answer
  case "$answer" in "$yes"|yes|Yes|YES) ;; *) echo; say home.stopped; pause_end; exit 3 ;; esac

  echo; say home.checkingRouter; risky=0
  while read -r port name advice; do
    if port_open "$router" "$port"; then
      risky=$((risky + 1))
      show_row caution "$(t home.port number "$port")" "$(t home.isOn feature "$(t "$name")")"
      wrap "$(t "$advice")" "    "
    fi
  done <<'PORTS'
21 home.ftp home.ftpAdvice
22 home.ssh home.sshAdvice
23 home.telnet home.telnetAdvice
2323 home.telnet home.telnetAdvice
7547 home.tr069 home.tr069Advice
PORTS
  [ "$risky" -eq 0 ] && show_row ok "$(t label.router)" "$(t home.nothingRisky)"

  echo; say home.searching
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
    case "$first" in ?[26ae]) label=$(t home.privateAddress) ;; esac
    [ "$ip" = "$router" ] && label=$(t home.yourRouter)
    printf '  %-16s %-18s %s\n' "$ip" "$mac" "$label"
  done < "$TMP/devices"
  echo; say home.found count "$(grep -c . "$TMP/devices")"
  echo
  echo "$(t result.whatToDo):"
  [ "$risky" -gt 0 ] && wrap "$(t home.turnOff)" "  - "
  wrap "$(t home.compare)" "  - "
  wrap "$(t home.notYours)" "  - "
  pause_end
  [ "$risky" -gt 0 ] && exit 1
  exit 0
}
[ "$1" = "--home" ] && home_scan

echo
say start.checking

if ! have curl; then
  [ "$JSON" -eq 1 ] && { check info label.websites finding.dnsNotTested tool curl; print_json unknown tools; exit 3; }
  echo; say result.notChecked
  check_tools missing.notNow || { pause_end; exit 3; }
fi

# ---- This computer's network settings ----
if [ "$(uname)" = "Darwin" ]; then
  DNS=$(scutil --dns | awk '/nameserver\[/{print $3}' | awk '!seen[$0]++')
  IFACE=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  SECURITY=$(ipconfig getsummary "$IFACE" 2>/dev/null | awk -F' : ' '/^ *Security/{print $2; exit}')
  # Newer versions of macOS hide the name
  WIFI_NAME=$(ipconfig getsummary "$IFACE" 2>/dev/null | sed -n 's/^ *SSID : //p' | head -1)
  [ "$WIFI_NAME" = "<redacted>" ] && WIFI_NAME=""
  PROXY=$(scutil --proxy | grep -E '(HTTPEnable|HTTPSEnable|SOCKSEnable|ProxyAutoConfigEnable) : 1')
  PROXY_SERVER=$(scutil --proxy | grep -E '(Proxy|Port|URLString) : ' | tr -s ' \n' ' ')
else
  DNS=$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | awk '!seen[$0]++')
  case "$DNS" in
    127.*) if have resolvectl; then
             REAL=$(resolvectl dns 2>/dev/null | sed 's/^[^:]*://' | tr ' ' '\n' |
                    sed 's/#.*//' | grep -E '[.:]' | awk '!seen[$0]++')
             [ -n "$REAL" ] && DNS=$REAL
           fi ;;
  esac
  IFACE=$(ip -4 route show default 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
  SECURITY=""; WIFI_NAME=""
  if have nmcli; then
    LINE=$(nmcli -t -f ACTIVE,SECURITY,SSID dev wifi 2>/dev/null | grep '^yes:' | head -1)
    if [ -n "$LINE" ]; then
      LINE=${LINE#yes:}; SECURITY=${LINE%%:*}
      WIFI_NAME=$(printf '%s' "${LINE#*:}" | sed 's/\\\(.\)/\1/g')   # nmcli puts a backslash before : and \
      [ -z "$SECURITY" ] && SECURITY=OPEN
    fi
  fi
  PROXY="${https_proxy:-}${HTTPS_PROXY:-}${http_proxy:-}"
  PROXY_SERVER="${https_proxy:-} ${HTTPS_PROXY:-} ${http_proxy:-}"
fi
WIFI_NAME=$(printf '%s' "$WIFI_NAME" | tr -d '\000-\037\177')
OWN_DNS=$(printf '%s\n' $DNS | sed 's/%.*//' | sort -u)
[ $# -gt 0 ] && DNS=$(printf '%s\n' $DNS "$@" | awk '!seen[$0]++')

case "$(echo "$SECURITY" | tr '[:lower:]' '[:upper:]')" in
  "")            check info label.wifi finding.wifiUnknown ;;
  *WPA*|*OWE*)   check ok label.wifi finding.wifiEncrypted type "$SECURITY" ;;
  *WEP*)         caution label.wifi finding.wifiWeak type "$SECURITY"; detail finding.wifiWeak "$SECURITY"; advise advice.wifiWeak ;;
  *NONE*|*OPEN*) caution label.wifi finding.wifiOpen; advise advice.wifiOpen ;;
  *)             check info label.wifi finding.wifiOther type "$SECURITY" ;;
esac

# Nobody can detect silent listening, so say how exposed this Wi-Fi is to it
case "$(echo "$SECURITY" | tr '[:lower:]' '[:upper:]')" in
  "")                      ;;
  *802.1X*|*EAP*|*ENT*)    check info label.listening finding.listeningOwnKeys ;;
  *WPA2*|*WPA1*|*WPA_*|WPA) check info label.listening finding.listeningMedium ;;
  *WPA3*|*OWE*|*SAE*)      check info label.listening finding.listeningLow ;;
  *WEP*|*NONE*|*OPEN*)     check info label.listening finding.listeningHigh ;;
esac

if [ -n "$PROXY" ]; then
  caution label.proxy finding.proxyOn; advise advice.proxy
  # Without any user name and password in the address
  detail finding.proxyOn "$(printf '%s' "$PROXY_SERVER" | sed 's#//[^/@]*@#//#g')"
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
  is_bad "$s" && { danger label.dnsServer finding.dnsMalicious; fact label.maliciousDns "$s"; explain meaning.dnsMalicious; suspect "$s"; }
done
fact label.dnsServers "$(echo $DNS)"

# ---- Where does this network send well-known sites? ----
# +noedns matters: some malicious servers send broken replies without it
ask() { dig +noedns +short +time=2 +tries=1 "@$1" "$2" A 2>/dev/null | only_ips; }
ask6() { dig +noedns +short +time=2 +tries=1 "@$1" "$2" AAAA 2>/dev/null | only_ip6s; }

lookup_server() {  # one server, all sites
  dig +noedns +time=2 +tries=2 "@$1" www.google.com A >/dev/null 2>&1 || return
  : > "$TMP/alive.$2"
  for h in $SITES; do
    for n in $TRIES; do { ask "$1" "$h"; ask6 "$1" "$h"; } | sed "s/^/$h /"; done
  done
}
lookup_system() {  # the way this computer's own programs do it
  for h in $SITES; do
    if have getent; then
      { getent ahostsv4 "$h"; getent ahostsv6 "$h"; } | awk '{print $1}'
    elif have dscacheutil; then
      dscacheutil -q host -a name "$h" | awk '/^ip(v6)?_address:/{print $2}'
    fi > "$TMP/system"
    { only_ips < "$TMP/system"; only_ip6s < "$TMP/system"; } | sed "s/^/$h /"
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
      fact label.dnsServer "$(t fact.noDirectAnswer server "$s")"
    elif [ ! -s "$TMP/dns.$i" ]; then
      FINISHED=0
      fact label.dnsServer "$(t fact.unreadable server "$s")"
    fi
  done
else
  LIMITED=1
  check info label.dnsServers finding.dnsNotTested tool dig
fi
wait
sort -u "$TMP"/dns.* > "$TMP/pairs"

# ---- Is the real site at that address? (certificate test) ----
test_cert() {
  case "$2" in *:*) address="[$2]" ;; *) address=$2 ;; esac
  # -v prints who issued the certificate, which is used further down
  info=$(curl -sv --noproxy '*' --connect-timeout 5 -m 8 -o /dev/null --resolve "$1:443:$address" "https://$1/" 2>&1)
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
    danger label.websites finding.sitesFake; fact label.fakeServer "$(t fact.knownBad site "$h" address "$ip")"
    explain meaning.sitesWrong; suspect "$ip"
  elif is_private "$ip"; then
    BLOCKED="$BLOCKED $h"; detail finding.sitesPrivate "$h $ip"
  elif [ "$status" = "badcert" ] && [ "$PORTAL" != "login" ]; then
    FAKE="$FAKE $h"
    danger label.websites finding.sitesBadCertificate; fact label.badCertificate "$h -> $ip"
    explain meaning.sitesWrong; suspect "$ip"
  fi
done < "$TMP/results"

if [ -n "$BLOCKED" ]; then
  fact label.privateAddress "$(printf '%s\n' $BLOCKED | sort -u | tr '\n' ' ')"
  caution label.websites finding.sitesPrivate; advise advice.sitesPrivate
fi
if [ "$GOOD" -gt 0 ]; then
  [ -z "$FAKE" ] && check ok label.websites finding.sitesReal count "$GOOD"
else
  FINISHED=0
  check info label.websites finding.sitesUnconfirmed
fi

# ---- Is something opening secure traffic with a certificate this computer trusts? ----
# Unrelated companies use different issuers, so one issuer for all of them is odd
cat "$TMP"/issuer.* 2>/dev/null | sort -u > "$TMP/issuers"
if [ "$(cut -d'|' -f1 "$TMP/issuers" | sort -u | grep -c .)" -ge 5 ]; then
  if [ "$(cut -d'|' -f2 "$TMP/issuers" | sort -u | grep -c .)" -eq 1 ]; then
    issuer=$(cut -d'|' -f2 "$TMP/issuers" | head -1)
    caution label.secureTraffic finding.trafficInspected name "$issuer"; detail finding.trafficInspected "$issuer"
    advise advice.trafficInspected; explain meaning.trafficInspected
  else
    check ok label.secureTraffic finding.trafficClean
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
    0) [ "$SECURE" -gt 0 ] && check ok label.securePages finding.pagesSecure count "$SECURE" ;;
    1) caution label.securePages finding.pagesOneInsecure; detail finding.pagesOneInsecure "$(echo $DOWN)"; advise advice.pagesOneInsecure; explain meaning.pagesInsecure ;;
    *) danger label.securePages finding.pagesInsecure; explain meaning.pagesInsecure ;;
  esac
  [ -n "$DOWN" ] && fact label.insecurePages "$(echo $DOWN)"
fi

# ---- This computer's own firewall (a tip, since it isn't about the network) ----
if [ "$(uname)" = "Darwin" ]; then
  case "$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null)" in
    *"State = 0"*) fact label.firewall "$(t fact.firewallOff)"
                   TIP=$(t advice.firewallMac) ;;
    *"State = "*)  check ok label.firewall finding.firewallOn ;;
  esac
elif grep -qs '^ENABLED=yes' /etc/ufw/ufw.conf || { have systemctl && systemctl is-active --quiet firewalld; }; then
  check ok label.firewall finding.firewallOn
else
  check info label.firewall finding.firewallUnknown
fi

# ---- Does DNS make up answers? ----
if have dig && [ "$PORTAL" != "login" ]; then
  MADE_UP="zz$RANDOM$RANDOM$RANDOM$RANDOM-check.com"
  for s in $DNS; do
    for n in $TRIES; do
      if [ -n "$(ask "$s" "$MADE_UP")" ]; then
        fact label.madeUpAnswers "$(t fact.madeUpBy server "$s")"
        caution label.dnsAnswers finding.dnsMadeUp; detail finding.dnsMadeUp "$s"; advise advice.dnsMadeUp
        break
      fi
    done
  done
fi

# ---- Is another device posing as the router? (ARP spoofing) ----
ROUTER_MAC2=$(mac_of "$ROUTER")
if [ -z "$ROUTER" ] || [ -z "$ROUTER_MAC2" ]; then
  check info label.router finding.routerUnknown
else
  TWINS=$(neighbours | awk -v ip="$ROUTER" -v mac="$ROUTER_MAC2" '$2 == mac && $1 != ip {print $1}' | sort -u)
  if [ -n "$TWINS" ]; then
    caution label.router finding.routerShared; detail finding.routerShared "$(echo $TWINS)"; advise advice.router; explain meaning.router
    fact label.router "$(t fact.sameAddress router "$ROUTER" hardware "$ROUTER_MAC2" others "$(echo $TWINS)")"
  elif [ -n "$ROUTER_MAC" ] && [ "$ROUTER_MAC" != "$ROUTER_MAC2" ]; then
    caution label.router finding.routerChanged; detail finding.routerChanged "$ROUTER_MAC"; advise advice.router; explain meaning.router
    fact label.router "$(t fact.changedAddress router "$ROUTER" before "$ROUTER_MAC" after "$ROUTER_MAC2")"
  else
    check ok label.router finding.routerOk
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
      fact label.newDns "$(echo $ADDED)"
      fact label.previousDns "$KNOWN"
      caution label.dnsSettings finding.dnsChanged; detail finding.dnsChanged "$(echo $ADDED)"; if [ "$JSON" -eq 1 ]; then advise advice.dnsChangedApp; else advise advice.dnsChanged command "wificheck --forget"; fi
      explain meaning.dnsChanged
      for s in $ADDED; do suspect "$s"; done
    else
      check ok label.dnsSettings finding.dnsSame
    fi
  elif [ "$LEVEL" -lt 2 ] && [ "$FINISHED" -eq 1 ]; then
    if mkdir -p "$STATE_DIR" 2>/dev/null &&
       printf '%s\t%s\n' "$ROUTER_MAC2" "$(echo $OWN_DNS)" >> "$STATE" 2>/dev/null; then
      check info label.dnsSettings finding.dnsFirstVisit
    fi
  fi
fi

# Changes one line of a small file: file, first column, then the other columns
save_line() {
  mkdir -p "$STATE_DIR" 2>/dev/null || return 1
  { FIRST="$2" awk -F'\t' '$1 != ENVIRON["FIRST"]' "$1" 2>/dev/null; printf '%s\t%s\n' "$2" "$3"; } > "$1.new" 2>/dev/null &&
    mv "$1.new" "$1"
}
known_line() {  # file, first column. Prints the other columns
  FIRST="$2" awk -F'\t' '$1 == ENVIRON["FIRST"] {print substr($0, length($1) + 2); exit}' "$1" 2>/dev/null
}

# ---- Is another device handling the IPv6 traffic? (fake router advertisements) ----
# A different device alone is normal on some networks. One that wasn't there before isn't
if [ -n "$ROUTER_MAC2" ] && { [ "$(uname)" = "Darwin" ] || have ip; }; then
  ROUTERS6=$(ipv6_routers "$IFACE")
  OTHERS6=$(printf '%s\n' "$ROUTERS6" | grep -vxF -e "$ROUTER_MAC2" -e unknown)
  KNOWN6=$(known_line "$IPV6" "$ROUTER_MAC2")
  NEW6=""
  for m in $OTHERS6; do case " $KNOWN6 " in *" $m "*) ;; *) NEW6="$NEW6 $m" ;; esac; done
  if [ -n "$KNOWN6" ] && [ -n "$NEW6" ]; then
    caution label.ipv6 finding.ipv6New; detail finding.ipv6New "$(echo $NEW6)"; advise advice.ipv6New; explain meaning.router
    fact label.ipv6 "$(t fact.ipv6Routers new "$(echo $NEW6)" router "$ROUTER_MAC2")"
  else
    case "$NL$ROUTERS6$NL" in
      "$NL$NL")            check info label.ipv6 finding.ipv6None ;;
      *"${NL}unknown$NL"*) check info label.ipv6 finding.ipv6Unknown ;;
      *) if [ -n "$OTHERS6" ]; then check info label.ipv6 finding.ipv6Other; else check ok label.ipv6 finding.ipv6Same; fi ;;
    esac
    # "none" records a visit, so a device that appears later is noticed
    [ -z "$KNOWN6" ] && [ "$LEVEL" -lt 2 ] && [ "$FINISHED" -eq 1 ] && save_line "$IPV6" "$ROUTER_MAC2" "$(echo none $OTHERS6)"
  fi
fi

# ---- Is this a copy of a Wi-Fi used before? ----
# Large networks have many routers with one name, so only weaker protection is a warning
case "$(echo "$SECURITY" | tr '[:lower:]' '[:upper:]')" in
  *WPA*|*SAE*|*802.1X*)  PROTECTION=2 ;;
  *WEP*)                 PROTECTION=1 ;;
  *OWE*|*NONE*|*OPEN*)   PROTECTION=0 ;;
  *)                     PROTECTION="" ;;
esac
if [ -n "$SECURITY" ] && [ -z "$WIFI_NAME" ]; then
  check info label.network finding.nameHidden
elif [ -n "$PROTECTION" ] && [ -n "$ROUTER_MAC2" ]; then
  IFS=$'\t' read -r BEFORE SEEN <<< "$(known_line "$NAMES" "$WIFI_NAME")"
  if [ -n "$BEFORE" ] && [ "$PROTECTION" -lt "$BEFORE" ]; then
    caution label.network finding.nameWeaker; detail finding.nameWeaker "$BEFORE $PROTECTION"
    advise advice.nameWeaker; explain meaning.nameWeaker
  else
    case " $SEEN " in
      "  ")                 NAME_FINDING=finding.nameFirst ;;
      *" $ROUTER_MAC2 "*)   NAME_FINDING=finding.nameSame ;;
      *)                    NAME_FINDING=finding.nameOtherRouter ;;
    esac
    SAVED=1
    if [ "$NAME_FINDING" != finding.nameSame ] || [ "$PROTECTION" != "$BEFORE" ]; then
      SAVED=0
      if [ "$LEVEL" -lt 2 ] && [ "$FINISHED" -eq 1 ]; then
        case " $SEEN " in *" $ROUTER_MAC2 "*) ;; *) SEEN="$SEEN $ROUTER_MAC2" ;; esac
        save_line "$NAMES" "$WIFI_NAME" "$PROTECTION"$'\t'"$(echo $SEEN)" && SAVED=1
      fi
    fi
    case "$NAME_FINDING" in
      finding.nameSame)        check ok label.network finding.nameSame ;;
      finding.nameOtherRouter) check info label.network finding.nameOtherRouter ;;
      *)                       [ "$SAVED" -eq 1 ] && check info label.network finding.nameFirst ;;
    esac
  fi
fi

# ---- What did the user mark safe or ignore? ----
# A mark counts only for this router, this finding and exactly these details
details_of() {  # finding key. Control characters are removed because the network chooses some of this text
  local found
  found=$(printf '%s' "$DETAILS" | awk -F'|' -v f="$1" '$1 == f {print substr($0, length(f) + 2)}' |
    sort -u | tr '\n' ' ' | tr -d '\000-\037\177')
  echo "${found:--}"
}
tag_of() {  # finding key. Prints safe, ignored or nothing
  local tag router finding details text wanted
  [ -n "$ROUTER_MAC2" ] && [ -s "$MARKED" ] || return 0
  wanted=$(details_of "$1"); wanted=${wanted% }
  while IFS=$'\t' read -r tag router finding details text; do
    [ "$router" = "$ROUTER_MAC2" ] && [ "$finding" = "$1" ] && [ "$details" = "$wanted" ] && { echo "$tag"; return 0; }
  done < "$MARKED"
}
: > "$TMP/unmarked"; TAGGED=""
while IFS='|' read -r status finding label text; do
  [ -n "$status" ] || continue
  tag=""; id=""; plain=$text
  if [ "$status" = caution ]; then
    tag=$(tag_of "$finding")
    [ -n "$ROUTER_MAC2" ] && id="$ROUTER_MAC2/$finding"
    case "$tag" in
      safe)    text="$text  [$(t mark.safe)]" ;;
      ignored) text="$text  [$(t mark.ignored)]" ;;
      *)       details=$(details_of "$finding")
               printf '%s\t%s\t%s\t%s\n' "$ROUTER_MAC2" "$finding" "${details% }" "$(printf '%s: %s' "$label" "$text" | tr -d '\000-\037\177')" >> "$TMP/unmarked" ;;
    esac
  fi
  TAGGED="$TAGGED$status|$finding|$label|$text$NL"
  [ "$JSON" -eq 1 ] || continue
  JSON_CHECKS="$JSON_CHECKS{\"status\":\"$status\",\"finding\":\"$finding\",\"label\":$(json_text "$label"),\"text\":$(json_text "$plain"),\"tag\":\"$tag\",\"id\":$(json_text "$id")},"
done <<< "$CHECKS"
CHECKS=$TAGGED

# ---- Result ----
banner() {  # color, text, symbol
  title="$2"
  [ "$SYMBOLS" -eq 1 ] && [ -n "$3" ] && title="$3  $2"
  printf '\n%s%56s%s\n%s  %s%s\n%s%56s%s\n\n' "$1" "" "$OFF" "$1" "$(pad "$title" 54)" "$OFF" "$1" "" "$OFF"
}
heading() { echo "$BOLD$1$OFF"; }
show_notes() { printf '%s' "$NOTES" | while read -r line; do wrap "$line" "  - "; done; }

if [ "$LEVEL" -eq 2 ]; then
  RC=2
  banner "$ON_RED" "$(t result.danger)" "$MARK_DANGER"
  heading "$(t result.whatToDo)"
  step 1 result.dangerDisconnect
  step 2 result.dangerNoSignIn
  step 3 result.dangerTellIt
  step 4 result.dangerClickedPast
elif [ "$FINISHED" -eq 0 ]; then
  RC=3
  banner "$ON_YELLOW" "$(t result.notChecked)"
  heading "$(t result.whatToDo)"
  if [ "$PORTAL" = "login" ]; then
    step 1 result.loginPage
    wrap "$(t result.loginPassword)" "     " "     "
    step 2 result.loginRunAgain
  else
    step 1 result.offlineConnect
    step 2 result.offlineHotspot
  fi
  [ -n "$NOTES" ] && { echo; say result.also; show_notes; }
elif [ "$LEVEL" -eq 1 ]; then
  RC=1
  banner "$ON_YELLOW" "$(t result.caution)"
  [ ! -s "$TMP/unmarked" ] && { say mark.allMarked; echo; }
  heading "$(t result.whatToDo)"; show_notes
else
  RC=0
  if [ "$LIMITED" -eq 1 ]; then
    banner "$ON_YELLOW" "$(t result.partly)"
    say result.partlyAdvice
  else
    banner "$ON_GREEN" "$(t result.ok)" "$MARK_OK"
    say result.okAdvice
  fi
fi

if [ -n "$MEANINGS" ]; then
  echo; heading "$(t meaning.title)"
  [ "$LEVEL" -eq 2 ] && explain meaning.notStolen
  printf '%s' "$MEANINGS" | while read -r line; do wrap "$line" "  - "; done
fi
if [ -n "$CHECKS" ]; then
  echo; heading "$(t result.checks)"
  for wanted in danger caution ok info; do   # problems first
    printf '%s' "$CHECKS" | while IFS='|' read -r status finding label text; do
      [ "$status" = "$wanted" ] && show_row "$status" "$label" "$text"
    done
  done
fi
if [ -n "$TIP" ] && [ "$LEVEL" -lt 2 ]; then
  echo; heading "$(t result.tip)"; wrap "$TIP" "  $YELLOW!$OFF "
fi
if [ -n "$FACTS" ]; then echo; heading "$(t result.details)"; printf '%s' "$FACTS"; fi
# Only a CAUTION result offers this, so signs of tampering can't be hidden
rm -f "$LAST"
if [ "$RC" -eq 1 ] && [ -n "$ROUTER_MAC2" ] && [ -s "$TMP/unmarked" ] &&
   mkdir -p "$STATE_DIR" 2>/dev/null && cp "$TMP/unmarked" "$LAST" 2>/dev/null; then
  echo; heading "$(t mark.title)"
  n=0
  while IFS=$'\t' read -r router finding details text; do n=$((n + 1)); echo "  $n. $text"; done < "$LAST"
  wrap "$(t mark.howSafe command "wificheck --safe 1")" "  " "  "
  wrap "$(t mark.howIgnore command "wificheck --ignore 1")" "  " "  "
  wrap "$(t mark.stillListed)" "  " "  "
fi
if [ -n "$SUSPECTS" ]; then   # only links, so wificheck itself never contacts the registry
  echo; heading "$(t lookup.title)"
  for s in $SUSPECTS; do echo "  https://search.arin.net/rdap/?query=$s"; done
  wrap "$(t lookup.help)" "  " "  "
fi
echo
echo "$GRAY$(t result.limit)$OFF"
echo
if [ "$JSON" -eq 1 ]; then
  case "$RC" in
    0) if [ "$LIMITED" -eq 1 ]; then print_json partly; else print_json ok; fi ;;
    1) print_json caution ;;
    2) print_json danger ;;
    *) print_json unknown "$PORTAL" ;;
  esac
  exit "$RC"
fi
[ "$LIMITED" -eq 1 ] && [ "$LEVEL" -lt 2 ] && check_tools missing.notNow && say missing.runAgain
pause_end
exit $RC
