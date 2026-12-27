#!/bin/bash
# Mac and Linux tests. Network commands are replaced with stand-ins, so no
# traffic is sent and every result can be produced on demand.
# Run: npm test
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d) || exit 1
trap 'rm -rf "$WORK"' EXIT
VERSION=$(node -p "require('$ROOT/package.json').version")
BUILT="$WORK/built files/$VERSION"
INSTALLER="$BUILT/Install WifiCheck.command"
node "$ROOT/scripts/build.mjs" --out "${BUILT%/*}" >/dev/null || exit 1
export HOME="$WORK/home" SHELL=/bin/bash WIFICHECK_LANG=en
unset XDG_STATE_HOME XDG_DATA_HOME http_proxy https_proxy HTTPS_PROXY
mkdir -p "$HOME/Desktop" "$WORK/bin"
cp "$BUILT/wificheck" "$WORK/wificheck"
STATE="$HOME/.local/state/wificheck/networks"
ROUTER_MAC=02:00:00:00:00:01
failed=0

stand_in() { { echo '#!/bin/bash'; cat; } > "$WORK/bin/$1"; chmod +x "$WORK/bin/$1"; }

# TEST_PROBLEM holds the problem a test wants, such as TEST_PROBLEM=badcert
stand_in curl <<'SH'
[ "$1" = --version ] && exit 0
[ "$TEST_PROBLEM" = offline ] && { case "$*" in *http_code*) printf 000 ;; esac; exit 7; }
url="${@: -1}"
case "$url" in
  *generate_204)        [ "$TEST_PROBLEM" = login ] && printf 302 || printf 204 ;;
  *hotspot-detect.html) echo "<html>Sign in</html>" ;;
  https://*)
    host=${url#https://}; host=${host%/}
    case "$*" in *"$host:443:[2001:db8::bad]"*) [ "$host" = github.com ] && exit 60 ;; esac
    [ "$TEST_PROBLEM" = badcert ] && [ "$host" = github.com ] && exit 60
    org="Issuer for $host"; [ "$TEST_PROBLEM" = inspected ] && org="Office Filter"; [ "$TEST_PROBLEM" = inspected2 ] && org="Another Filter"; [ "$TEST_PROBLEM" = quotes ] && org='A "B" \ C'
    echo "*  issuer: C=US; O=$org; CN=Test" >&2 ;;
  http://github.com/)   case "$TEST_PROBLEM" in downgrade*) printf '200 ' ;; *) printf '301 %s' "https://github.com/" ;; esac ;;
  http://www.paypal.com/) [ "$TEST_PROBLEM" = downgrade2 ] && printf '200 ' || printf '301 %s' "https://www.paypal.com/" ;;
  http://*)             printf '301 %s' "https://${url#http://}" ;;
esac
SH
stand_in dig <<'SH'
[ "$TEST_PROBLEM" = nodig ] && exit 1
[ "$1" = -v ] && exit 0
case "$*" in
  *AAAA*) case "$TEST_PROBLEM" in fake6) echo 2001:db8::bad ;; private6) echo fd00::9 ;; esac ;;
  *-check.com*) [ "$TEST_PROBLEM" = madeup ] && echo 203.0.113.9 ;;
  *) case "$TEST_PROBLEM" in knownbad) echo 147.45.69.3 ;; private) echo 10.0.0.9 ;; *) echo 203.0.113.5 ;; esac ;;
esac
exit 0
SH
stand_in getent <<'SH'
[ "$TEST_PROBLEM" = offline ] || echo "203.0.113.5 STREAM"
SH
stand_in scutil <<'SH'
[ "$1" = --dns ] && echo "  nameserver[0] : 192.0.2.1"
exit 0
SH
stand_in route <<'SH'
echo "    gateway: 192.168.1.1"; echo "  interface: en0"
SH
stand_in ipconfig <<'SH'
echo "  SSID : ${TEST_NAME-Office : 2}"
[ "$TEST_PROBLEM" = open ] && echo "  Security : NONE" || echo "  Security : WPA2_PSK"
SH
stand_in nmcli <<'SH'
name=$(printf '%s' "${TEST_NAME-Office : 2}" | sed 's/:/\\:/g')
[ "$TEST_PROBLEM" = open ] && echo "yes::$name" || echo "yes:WPA2:$name"
SH
stand_in arp <<SH
echo "? (192.168.1.1) at $ROUTER_MAC on en0"
[ "\$TEST_PROBLEM" = twin ] && echo "? (192.168.1.77) at $ROUTER_MAC on en0"
exit 0
SH
stand_in ip <<SH
case "\$*" in
  "-6 route"*) [ -n "\$TEST_ROUTER6" ] && echo "default via fe80::1 dev eth0 proto ra" ;;
  "-6 neigh"*) echo "fe80::1 dev eth0 lladdr \$TEST_ROUTER6 router REACHABLE" ;;
  *route*) echo "default via 192.168.1.1 dev eth0" ;;
  *neigh*) echo "192.168.1.1 dev eth0 lladdr $ROUTER_MAC REACHABLE"
           [ "\$TEST_PROBLEM" = twin ] && echo "192.168.1.77 dev eth0 lladdr $ROUTER_MAC REACHABLE" ;;
esac
exit 0
SH
stand_in ndp <<'SH'
[ -n "$TEST_ROUTER6" ] || exit 0
case "$1" in
  -rn) echo "fe80::1%en0 if=en0, flags=, pref=medium, expire=29m"; echo "fe80::%utun0 if=utun0, flags=IST, pref=medium, expire=Never" ;;
  -an) echo "fe80::1%en0  $TEST_ROUTER6  en0 23h R R" ;;
esac
SH
export PATH="$WORK/bin:$PATH"

pass() { echo "ok    $1"; }
fail() { echo "FAIL  $1"; failed=1; [ -n "$2" ] && printf '%s\n' "$2" | sed 's/^/      /'; }

expect() {  # name, problem, exit code, then text the output must contain
  name=$1; problem=$2; code=$3; shift 3
  output=$(TEST_PROBLEM="$problem" bash "$WORK/wificheck" </dev/null 2>&1); got=$?
  [ "$got" -eq "$code" ] || { fail "$name: exit code $got, expected $code" "$output"; return; }
  for text in "$@"; do
    case "$output" in *"$text"*) ;; *) fail "$name: missing \"$text\"" "$output"; return ;; esac
  done
  pass "$name"
}

if cmp -s "$INSTALLER" "$BUILT/Install WifiCheck.cmd"; then pass "both installers are identical"
else fail "the two installers differ"; fi
if LC_ALL=C grep -q '[^ -~[:cntrl:]]' "$INSTALLER"; then fail "the installer must stay plain ASCII"
else pass "the installer is plain ASCII"; fi
# Windows needs CRLF in its part, and bash needs LF everywhere else
if awk 'NR == 1 {next} $0 == "CMDBLOCK" {unix = 1}
        !unix && !/\r$/ {bad = 1} unix && /\r$/ {bad = 1} END {exit bad || !unix}' "$INSTALLER"
then pass "line endings are correct"; else fail "line endings are wrong"; fi

build_in() {  # contents of build.config.json, then build arguments
  rm -rf "$WORK/project"; mkdir "$WORK/project"
  mkdir "$WORK/project/app"; cp -R "$ROOT/app/src" "$WORK/project/app"
  cp -R "$ROOT/src" "$ROOT/scripts" "$ROOT/locales" "$ROOT/package.json" "$WORK/project"
  if [ -d "$WORK/languages" ]; then cp "$WORK/languages/"* "$WORK/project/locales"; fi
  echo "$1" > "$WORK/project/build.config.json"; shift
  (cd "$WORK" && node project/scripts/build.mjs "$@" 2>&1)
}
unset INIT_CWD   # npm test sets this, and it would change where --out points
build_in '{"outputDir": "my builds"}' >/dev/null
if [ -x "$WORK/project/my builds/$VERSION/Install WifiCheck.command" ]; then pass "outputDir setting"; else fail "outputDir setting"; fi
build_in '{"outputDir": "~/built"}' >/dev/null
if [ -e "$HOME/built/$VERSION/wificheck-windows.zip" ]; then pass "outputDir in the home folder"; else fail "outputDir in the home folder"; fi
build_in '{"outputDir": "unused"}' --out elsewhere >/dev/null
if [ -e "$WORK/elsewhere/$VERSION/wificheck-mac-linux.zip" ] && [ ! -e "$WORK/project/unused" ]; then pass "--out"; else fail "--out"; fi
output=$(build_in '{"outputDir": ""}')
case "$?$output" in 1*"needs a folder path"*) pass "empty outputDir is refused" ;; *) fail "empty outputDir is refused" "$output" ;; esac

# A made-up language, xx, with accents, a quote, a backslash and one regional difference
mkdir "$WORK/languages"
cat > "$WORK/languages/xx.json" <<'JSON'
{"label": {"wifi": "R\u00e9seau", "router": "\u8def\u7531\u5668"},
 "finding": {"wifiEncrypted": "prot\u00e9g\u00e9 ({type}), c'est \\ `echo no` $HOME"},
 "result": {"ok": "TOUT VA BIEN \u2013 OK", "checks": "Contr\u00f4les"}}
JSON
echo '{"result": {"ok": "OK, REGION"}}' > "$WORK/languages/xx-YY.json"
output=$(build_in '{"outputDir": "dist"}')
TRANSLATED="$WORK/project/dist/$VERSION/wificheck"
case "$output" in *"aren't translated yet"*) pass "build reports missing translations" ;; *) fail "build reports missing translations" "$output" ;; esac
if LC_ALL=C grep -q '[^ -~[:cntrl:]]' "$TRANSLATED"; then fail "translations are stored as plain ASCII"; else pass "translations are stored as plain ASCII"; fi

expect_language() {  # name, language settings, then text the output must contain
  name=$1; settings=$2; shift 2
  output=$(env -u WIFICHECK_LANG -u LC_ALL -u LC_CTYPE -u LC_MESSAGES -u LANG $settings bash "$TRANSLATED" </dev/null 2>&1)
  for text in "$@"; do
    case "$output" in *"$text"*) ;; *) fail "$name: missing \"$text\"" "$output"; return ;; esac
  done
  pass "$name"
}
expect_language "system language"          LANG=xx_ZZ.UTF-8        "TOUT VA BIEN" "Websites          lead to"
expect_language "accents, quotes and columns" LANG=xx_ZZ.UTF-8     'Réseau            protégé (WPA2' "c'est \\ \`echo no\` \$HOME" "路由器               no sign"
expect_language "regional language"        LANG=xx_YY.UTF-8        "OK, REGION" "Réseau"
expect_language "WIFICHECK_LANG"           "LANG=en_US.UTF-8 WIFICHECK_LANG=xx-yy" "OK, REGION"
expect_language "language without a translation" LANG=qq_QQ.UTF-8  "OK - NO PROBLEMS FOUND"
expect_language "terminal without UTF-8"   LANG=xx_ZZ              "OK - NO PROBLEMS FOUND"
bash "$TRANSLATED" --forget >/dev/null

refuse() {  # name, language file, text of the error
  echo "$2" > "$WORK/languages/xx.json"
  output=$(build_in '{"outputDir": "dist"}')
  case "$?$output" in 1*"$3"*) pass "$1" ;; *) fail "$1" "$output" ;; esac
}
refuse "unknown message is refused"      '{"result": {"okk": "x"}}'                "isn't in en.json"
refuse "wrong placeholder is refused"    '{"finding": {"wifiEncrypted": "{typ}"}}' "must use these placeholders: {type}"
refuse "terminal codes are refused"      '{"result": {"ok": "\u001b[2J"}}'         "hidden character"
rm -r "$WORK/languages"

output=$(bash "$WORK/wificheck" --version)
if [ "$output" = "wificheck $VERSION" ]; then pass "--version"; else fail "--version" "$output"; fi

output=$(bash "$WORK/wificheck" --about)
case "$output" in "wificheck $VERSION"*"Nikko Mesina"*github.com/rocketbean*linkedin.com/in/castmonkeys*) pass "--about" ;; *) fail "--about" "$output" ;; esac

expect "first visit"             ""         0 "OK - NO PROBLEMS FOUND" "first visit"
expect "second visit"            ""         0 "OK - NO PROBLEMS FOUND" "same as last time"
case "$output" in
  *"could mean"*|*arin.net*) fail "a clean result has no explanations or links" "$output" ;;
  *) pass "a clean result has no explanations or links" ;;
esac
expect "wrong certificate"       badcert    2 "DO NOT USE THIS WI-FI" "github.com -> 203.0.113.5" "What this could mean" "doesn't mean your accounts were stolen" "arin.net/rdap/?query=203.0.113.5"
expect "known fake server"       knownbad   2 "DO NOT USE THIS WI-FI" "147.45.69.3 (known)" "fake sign-in pages" "arin.net/rdap/?query=147.45.69.3"
expect "two insecure sites"      downgrade2 2 "DO NOT USE THIS WI-FI" "several sites are kept on insecure pages"
expect "one insecure site"       downgrade1 1 "CAUTION" "one site stayed on an insecure page"
expect "traffic inspected"       inspected  1 "CAUTION" "inspected by Office Filter"
expect "second device as router" twin       1 "CAUTION" "same address as 192.168.1.77" "someone else's device"
expect "made-up DNS answers"     madeup     1 "CAUTION" "made up for sites that don't exist"
expect "private addresses"       private    1 "CAUTION" "some point to a private address"
expect "open Wi-Fi"              open       1 "CAUTION" "open, with no password"
expect "login page"              login      3 "COULD NOT CHECK" "has a login page"
expect "offline"                 offline    3 "COULD NOT CHECK" "Make sure you're connected"
expect "dig missing"             nodig      0 "PARTLY CHECKED" "not tested one by one"

expect "fake site over IPv6"     fake6      2 "DO NOT USE THIS WI-FI" "github.com -> 2001:db8::bad"
expect "private IPv6 address"    private6   1 "CAUTION" "some point to a private address"

printf '%s\t198.51.100.1\n' "$ROUTER_MAC" > "$STATE"
expect "DNS changed"             ""         1 "CAUTION" "changed since last time" "198.51.100.1" "nobody you trust changed this"
expect "private addresses get no link" private 1 "CAUTION"
case "$output" in *"query=10.0.0.9"*|*"query=192.168"*) fail "a private address got a link" "$output" ;; esac

# Marking: wificheck run by hand, with the problem it should find
run() { problem=$1; shift; output=$(TEST_PROBLEM="$problem" bash "$WORK/wificheck" "$@" </dev/null 2>&1); code=$?; }
shows() {  # name, exit code, text it must contain, text it must not contain
  if [ "$code" -ne "$2" ]; then fail "$1: exit code $code, expected $2" "$output"; return; fi
  case "$output" in *"$3"*) ;; *) fail "$1: missing \"$3\"" "$output"; return ;; esac
  if [ -n "$4" ]; then case "$output" in *"$4"*) fail "$1: should not show \"$4\"" "$output"; return ;; esac; fi
  pass "$1"
}
bash "$WORK/wificheck" --forget >/dev/null
run "" --safe 1;            shows "nothing to mark yet" 1 "no item with that number"
run inspected;              shows "offers to mark a caution" 1 "1. Secure traffic: inspected by Office Filter" "[marked safe]"
run "" --safe 2;            shows "wrong number" 1 "no item with that number"
run "" --safe 1;            shows "mark safe" 0 "Marked safe: Secure traffic"
run inspected;              shows "marked item is still listed, and still CAUTION" 1 "inspected by Office Filter  [marked safe]" "Already know about this?"
run inspected2;             shows "changed details lose the tag" 1 "inspected by Another Filter" "[marked safe]"
run "" --ignore 1;          shows "ignore" 0 "Ignored: Secure traffic"
run inspected2;             shows "ignored item is tagged" 1 "inspected by Another Filter  [ignored]"
run "" --marked;            shows "list marks" 0 "2. Secure traffic: inspected by Another Filter [ignored], router $ROUTER_MAC"
OTHER_ROUTER=02:00:00:00:00:99
sed "s/$ROUTER_MAC/$OTHER_ROUTER/" "$WORK/bin/arp" > "$WORK/arp"; sed "s/$ROUTER_MAC/$OTHER_ROUTER/" "$WORK/bin/ip" > "$WORK/ip"
mkdir "$WORK/other"; mv "$WORK/arp" "$WORK/ip" "$WORK/other"; chmod +x "$WORK/other/"*
SAVED_PATH=$PATH; PATH="$WORK/other:$PATH"
run inspected;              shows "a mark doesn't count on another network" 1 "inspected by Office Filter" "[marked safe]"
PATH=$SAVED_PATH
run knownbad;               shows "tampering can't be marked" 2 "DO NOT USE" "Already know about this?"
run "" --safe 1;            shows "nothing to mark after tampering" 1 "no item with that number"
run "" --unmark 1;          shows "unmark" 0 "The mark is removed"
run inspected;              shows "unmarked item has no tag" 1 "inspected by Office Filter" "[marked safe]"
run "" --unmark all;        shows "unmark all" 0 "removed"
run "" --marked;            shows "no marks left" 0 "haven't marked anything"
run twin;                   run "" --ignore 1; run twin
shows "mark a router warning" 1 "[ignored]"

# Networks used before: the same name with weaker protection, and new IPv6 routers
bash "$WORK/wificheck" --forget >/dev/null
run open;                   shows "a new open network is only open" 1 "open, with no password" "weaker protection"
run "";                     shows "better protection is fine" 0 "same name, router and type of protection"
run open;                   shows "same name with weaker protection" 1 "same name as before, but weaker protection"
run open;                   shows "the weaker one isn't learned" 1 "but weaker protection"
TEST_NAME="Other" run open; shows "another name isn't compared" 1 "first visit" "weaker protection"
TEST_NAME='back\slash' run ""; TEST_NAME='back\slash' run ""
shows "a name with a backslash" 0 "same name, router"
TEST_NAME="<redacted>"; [ "$(uname)" = Darwin ] || TEST_NAME=""
export TEST_NAME; run "";   shows "a hidden name isn't compared" 0 "the Wi-Fi name isn't visible"; unset TEST_NAME
PATH="$WORK/other:$PATH"
run "";                     shows "another router with the same name" 0 "same name, new router"
PATH=$SAVED_PATH
export TEST_ROUTER6=$ROUTER_MAC
run "";                     shows "IPv6 through the same router" 0 "uses the same router"
TEST_ROUTER6=02:00:00:00:00:66
run "";                     shows "a new IPv6 router" 1 "goes through a device that wasn't here before" "different router"
run "" --safe 1;            shows "mark a new IPv6 router" 0 "Marked safe: IPv6"
run "";                     shows "a marked IPv6 router is tagged" 1 "[marked safe]"
bash "$WORK/wificheck" --forget >/dev/null
run "";                     shows "a different IPv6 router on the first visit" 0 "uses a different router"
run "";                     shows "a known IPv6 router" 0 "uses a different router"
unset TEST_ROUTER6

# --json: each line of the script is one thing that must be true about the result
json() {  # name, problem, exit code, JavaScript condition on r
  run "$2" --json
  if [ "$code" -eq "$3" ] && node -e 'const r = JSON.parse(process.argv[1]); process.exit(eval(process.argv[2]) ? 0 : 1)' "$output" "$4" 2>/dev/null
  then pass "$1"; else fail "$1 (exit code $code)" "$output"; fi
}
bash "$WORK/wificheck" --forget >/dev/null
json "JSON: ok"       ""       0 'r.result === "ok" && r.version && r.checks.length > 4 && !r.suspects.length && !r.meanings.length'
json "JSON: caution"  inspected 1 'r.result === "caution" && r.advice.length === 1 && r.checks.some(c => c.id.endsWith("/finding.trafficInspected") && !c.tag)'
json "JSON: danger"   knownbad 2 'r.result === "danger" && r.suspects[0] === "147.45.69.3" && r.facts.some(f => f.text.includes("->"))'
json "JSON: offline"  offline  3 'r.result === "unknown" && r.reason === "offline"'
json "JSON: login page" login  3 'r.result === "unknown" && r.reason === "login"'
json "JSON: dig missing" nodig 0 'r.result === "partly"'
json "JSON: quotes and backslashes" quotes 1 'r.checks.some(c => c.text.includes("A \"B\" \\ C"))'
run inspected
run "" --safe "$ROUTER_MAC/finding.trafficInspected"; shows "mark by name" 0 "Marked safe"
json "JSON: tag"      inspected 1 'r.checks.some(c => c.tag === "safe" && !c.text.includes("["))'
run "" --unmark "$ROUTER_MAC/finding.trafficInspected"; shows "unmark by name" 0 "removed"
json "JSON: tag removed" inspected 1 'r.checks.every(c => !c.tag)'

bash "$WORK/wificheck" --forget >/dev/null
if [ ! -e "$STATE" ] && [ ! -e "${STATE%/*}" ]; then pass "--forget"; else fail "--forget left $STATE"; fi

if [ "$(uname -s)" = Darwin ]; then ICON="$HOME/Desktop/WifiCheck terminal.command"; RC="$HOME/.bash_profile"
else ICON="$HOME/.local/share/applications/wificheck.desktop"; RC="$HOME/.bashrc"; fi
BIN="$HOME/.local/bin/wificheck"
"$BUILT/wificheck" --install </dev/null >/dev/null 2>&1
if [ -x "$BIN" ]; then pass "install from the terminal version"; else fail "install from the terminal version"; fi
"$BIN" --uninstall >/dev/null 2>&1
echo "# my own settings" > "$RC"
output=$(bash "$INSTALLER" </dev/null 2>&1); code=$?
if [ $code -eq 0 ] && [ -x "$BIN" ] && [ -e "$ICON" ]; then pass "install"; else fail "install" "$output"; fi
found=$(bash -c '. "$1"; command -v wificheck' _ "$RC")
if [ "$found" = "$BIN" ]; then pass "wificheck command is found"; else fail "wificheck command: found \"$found\""; fi
output=$("$BIN" --uninstall 2>&1)
if [ ! -e "$BIN" ] && [ ! -e "$ICON" ] && ! grep -q WiFi "$RC" && grep -q "my own settings" "$RC"
then pass "uninstall"; else fail "uninstall" "$output"; fi
mkdir -p "${BIN%/*}"; echo "another program" > "$BIN"
if ! bash "$INSTALLER" </dev/null >/dev/null 2>&1 && grep -q "another program" "$BIN"
then pass "install keeps an unrelated wificheck"; else fail "install replaced an unrelated wificheck"; fi

echo
if [ $failed -eq 0 ]; then echo "All tests passed."; else echo "Some tests failed."; fi
exit $failed
