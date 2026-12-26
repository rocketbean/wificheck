#!/usr/bin/env python3
"""wifi_check - is the network I'm on safe to use?

Run:   python3 wifi_check.py          (Windows: py wifi_check.py)

Works on macOS, Linux and Windows with Python 3.8+. Nothing to install.
It only reads information. It never changes your device or the router.
It looks up a few well-known sites and contacts Cloudflare or Google DNS to compare.

Exit codes: 0 no problems found, 1 caution, 2 danger, 3 could not check
"""
import argparse
import collections
import concurrent.futures
import http.client
import ipaddress
import json
import os
import platform
import random
import re
import socket
import ssl
import string
import struct
import subprocess
import sys
import urllib.request

# Addresses seen in a real router attack. Add more here if you find them.
KNOWN_BAD = {
    "83.141.73.50": "malicious DNS server",
    "77.73.131.151": "malicious DNS server",
    "147.45.69.3": "fake website server",
}

SITES = [
    "aadcdn.msftauth.net",
    "login.microsoftonline.com",
    "accounts.google.com",
    "www.google.com",
    "www.apple.com",
    "github.com",
    "www.paypal.com",
    "www.facebook.com",
]

TRIES = 3  # some bad servers only lie part of the time
OK, INFO, CAUTION, DANGER = "OK", "INFO", "CAUTION", "DANGER"
SYSTEM = platform.system()


# ---------- reading this device's network settings ----------

def run(*cmd):
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                           stdin=subprocess.DEVNULL, timeout=20)
        return p.stdout.decode("utf-8", "replace")
    except (OSError, subprocess.SubprocessError):
        return ""


def clean_ips(values):
    """Valid, unique addresses, in order."""
    out = []
    for v in values:
        v = str(v).strip()
        try:
            ip = ipaddress.ip_address(v.split("%")[0])
        except ValueError:
            continue
        # Windows lists fec0:0:0:ffff::1-3 when no IPv6 DNS is set
        if str(ip).startswith("fec0:") or v in out:
            continue
        out.append(v)
    return out


def parse_scutil(text):
    return clean_ips(re.findall(r"nameserver\[\d+\]\s*:\s*(\S+)", text))


def parse_resolv_conf(text):
    return clean_ips(re.findall(r"^\s*nameserver\s+(\S+)", text, re.M))


def parse_resolvectl(text):
    return clean_ips(w.split("#")[0] for line in text.splitlines()
                     for w in line.split(":", 1)[-1].split())


def parse_windows(text):
    try:
        data = json.loads(text)
    except ValueError:
        return None, []
    rows = data if isinstance(data, list) else [data]
    gateways = clean_ips(r.get("gw") or "" for r in rows)
    dns = []
    for r in rows:
        d = r.get("dns") or []
        dns += [d] if isinstance(d, str) else d
    return (gateways[0] if gateways else None), clean_ips(dns)


def network_settings():
    """Return (gateway, [dns servers])."""
    if SYSTEM == "Darwin":
        m = re.search(r"gateway:\s*(\S+)", run("route", "-n", "get", "default"))
        return (m.group(1) if m else None), parse_scutil(run("scutil", "--dns"))
    if SYSTEM == "Windows":
        script = ("@(Get-NetIPConfiguration | Where-Object {$_.IPv4DefaultGateway} | "
                  "ForEach-Object { @{gw=[string]($_.IPv4DefaultGateway.NextHop | "
                  "Select-Object -First 1); dns=@($_.DNSServer.ServerAddresses)} }) | "
                  "ConvertTo-Json -Depth 4 -Compress")
        return parse_windows(run("powershell", "-NoProfile", "-NonInteractive",
                                 "-Command", script))
    m = re.search(r"default via (\S+)", run("ip", "route", "show", "default"))
    try:
        with open("/etc/resolv.conf", encoding="utf-8", errors="replace") as f:
            dns = parse_resolv_conf(f.read())
    except OSError:
        dns = []
    if not dns or all(d.startswith("127.") for d in dns):
        dns = parse_resolvectl(run("resolvectl", "dns")) or dns
    return (m.group(1) if m else None), dns


def wifi_security():
    """Text such as WPA2_PSK, or None if unknown or not on Wi-Fi."""
    if SYSTEM == "Darwin":
        m = re.search(r"interface:\s*(\S+)", run("route", "-n", "get", "default"))
        text = run("ipconfig", "getsummary", m.group(1)) if m else ""
        m = re.search(r"^\s*Security\s*:\s*(.+)$", text, re.M)
        return m.group(1).strip() if m else None
    if SYSTEM == "Windows":
        m = re.search(r"^\s*Authentication\s*:\s*(.+)$",
                      run("netsh", "wlan", "show", "interfaces"), re.M)
        return m.group(1).strip() if m else None
    for line in run("nmcli", "-t", "-f", "ACTIVE,SECURITY", "dev", "wifi").splitlines():
        if line.startswith("yes:"):
            return line[4:].strip() or "OPEN"
    return None


# ---------- network probes ----------

def dns_query(server, name, timeout=2.5):
    """Ask one server for A records. Returns a list of IPs, or None if no reply."""
    qid = random.randrange(65536)
    question = b"".join(bytes([len(p)]) + p.encode() for p in name.split("."))
    question += b"\0" + struct.pack(">HH", 1, 1)
    packet = struct.pack(">HHHHHH", qid, 0x0100, 1, 0, 0, 0) + question
    try:
        family, kind, proto, _, addr = socket.getaddrinfo(
            server, 53, type=socket.SOCK_DGRAM)[0]
        with socket.socket(family, kind, proto) as s:
            s.settimeout(timeout)
            s.connect(addr)
            s.send(packet)
            data = s.recv(4096)
    except OSError:
        return None
    if len(data) < 12 or struct.unpack(">H", data[:2])[0] != qid:
        return None
    answers, pos, ips = struct.unpack(">H", data[6:8])[0], len(packet), []
    try:
        for _ in range(answers):
            while data[pos] and data[pos] < 192:
                pos += data[pos] + 1
            pos += 2 if data[pos] >= 192 else 1
            rtype, _, _, size = struct.unpack(">HHIH", data[pos:pos + 10])
            pos += 10
            if rtype == 1 and size == 4:
                ips.append(socket.inet_ntoa(data[pos:pos + 4]))
            pos += size
    except (IndexError, struct.error, OSError):
        pass  # keep whatever was readable
    return ips


def system_lookup(name):
    try:
        return sorted({a[4][0] for a in socket.getaddrinfo(
            name, 443, socket.AF_INET, socket.SOCK_STREAM)})
    except OSError:
        return []


def trusted_lookup(name, ctx):
    """Look a name up over an encrypted connection the Wi-Fi can't alter."""
    for server, path in (("1.1.1.1", "/dns-query"), ("8.8.8.8", "/resolve")):
        conn = http.client.HTTPSConnection(server, timeout=5, context=ctx)
        try:
            conn.request("GET", "%s?name=%s&type=A" % (path, name),
                         headers={"Accept": "application/dns-json"})
            reply = json.loads(conn.getresponse().read().decode())
            ips = [a["data"] for a in reply.get("Answer", []) if a.get("type") == 1]
            if ips:
                return ips
        except (OSError, ValueError, http.client.HTTPException):
            pass
        finally:
            conn.close()
    return []


def check_cert(ip, host, ctx):
    """Return (status, detail). status: ok, badcert or noconnect."""
    try:
        with socket.create_connection((ip, 443), timeout=6) as raw:
            with ctx.wrap_socket(raw, server_hostname=host) as tls:
                issuer = {k: v for part in tls.getpeercert().get("issuer", ())
                          for k, v in part}
                return "ok", issuer.get("organizationName", "")
    except ssl.SSLCertVerificationError as e:
        return "badcert", e.verify_message
    except OSError as e:  # includes timeouts and other TLS failures
        return "noconnect", str(e)


def captive_portal():
    """'open', 'portal' (login page or altered page) or 'offline'."""
    replied = False
    for host, path, status, body in (
            ("connectivitycheck.gstatic.com", "/generate_204", 204, b""),
            ("captive.apple.com", "/hotspot-detect.html", 200, b"Success")):
        conn = http.client.HTTPConnection(host, timeout=6)
        try:
            conn.request("GET", path)
            r = conn.getresponse()
            if r.status == status and body in r.read(4096):
                return "open"
            replied = True
        except (OSError, http.client.HTTPException):
            pass
        finally:
            conn.close()
    return "portal" if replied else "offline"


def make_context():
    ctx = ssl.create_default_context()
    if not ctx.cert_store_stats()["x509_ca"]:
        # Some Python installs ship without root certificates
        for path in ("/etc/ssl/cert.pem", "/etc/ssl/certs/ca-certificates.crt",
                     "/etc/pki/tls/certs/ca-bundle.crt"):
            if os.path.exists(path):
                ctx.load_verify_locations(path)
                break
    return ctx


# ---------- the checks ----------

class Report:
    def __init__(self):
        self.findings, self.advice = [], []

    def add(self, level, title, detail="", advice=None):
        self.findings.append({"level": level, "title": title, "detail": detail})
        if advice and advice not in self.advice:
            self.advice.append(advice)

    def has(self, level):
        return any(f["level"] == level for f in self.findings)


LEAVE = "Disconnect now and use your phone's mobile data or hotspot instead."
NO_LOGIN = "Don't sign in, bank or pay on this network. Never click past a certificate warning."
FIX_ROUTER = ("If it's your router: check the DNS in its LAN/DHCP and Internet settings, change "
              "the admin password, update the firmware, or ask your internet provider for help.")
CHANGE_PW = ("If you already signed in here and clicked past a warning, change those passwords "
             "from a safe connection.")
DANGER_ADVICE = (LEAVE, NO_LOGIN, CHANGE_PW, FIX_ROUTER)


def danger(rep, title, detail):
    rep.add(DANGER, title, detail)
    for a in DANGER_ADVICE:
        if a not in rep.advice:
            rep.advice.append(a)


def check_wifi(rep):
    sec = wifi_security()
    if not sec:
        rep.add(INFO, "Wi-Fi security type unknown", "You may be on a cable, or it isn't visible.")
    elif re.search(r"\bWEP\b", sec, re.I):
        rep.add(CAUTION, "Wi-Fi uses old, broken security", sec,
                "Use a VPN or mobile data. If it's your router, switch it to WPA2 or WPA3.")
    elif re.search(r"none|open", sec, re.I):
        rep.add(CAUTION, "Wi-Fi has no password protection", sec,
                "This is an open network. Prefer mobile data or a trusted VPN for private things.")
    else:
        rep.add(OK, "Wi-Fi is encrypted", sec)


def check_proxy(rep):
    proxies = {k: v for k, v in urllib.request.getproxies().items()
               if k in ("http", "https", "socks", "all")}
    if proxies:
        # Leave out the addresses: they can contain a username and password
        rep.add(CAUTION, "Your web traffic goes through a proxy", ", ".join(sorted(proxies)),
                "If you, your workplace or your VPN didn't set a proxy, remove it in network settings.")
    else:
        rep.add(OK, "No proxy is set")


def check_dns_addresses(rep, servers):
    bad = [s for s in servers if s in KNOWN_BAD]
    if bad:
        danger(rep, "This network uses a known malicious DNS server", ", ".join(bad))
    elif servers:
        rep.add(OK, "DNS servers are not on the known-bad list", ", ".join(servers))
    else:
        rep.add(INFO, "Couldn't read this device's DNS servers")


def check_sites(rep, servers, ctx, portal):
    """Compare what this network says with a trusted source, then test certificates."""
    with concurrent.futures.ThreadPoolExecutor(24) as pool:
        trusted = dict(zip(SITES, pool.map(lambda h: trusted_lookup(h, ctx), SITES)))
        jobs = {(s, h, n): pool.submit(dns_query, s, h)
                for s in servers for h in SITES for n in range(TRIES)}
        local = dict(zip(SITES, pool.map(system_lookup, SITES)))

        seen = collections.defaultdict(set)  # (host, ip) -> who gave it
        answered = set()
        for (server, host, _), job in jobs.items():
            ips = job.result()
            if ips is not None:
                answered.add(server)
            for ip in ips or []:
                seen[host, ip].add(server)
        for host, ips in local.items():
            for ip in ips:
                seen[host, ip].add("this device")

        pairs = set(seen) | {(h, ip) for h, ips in trusted.items() for ip in ips[:2]}
        results = dict(zip(pairs, pool.map(lambda p: check_cert(p[1], p[0], ctx), pairs)))

    silent = [s for s in servers if s not in answered]
    if silent:
        rep.add(INFO, "Some DNS servers didn't answer directly", ", ".join(silent))
    if not seen:
        rep.add(CAUTION, "Website lookups didn't work", "No DNS answers were received.",
                "Reconnect to the network and run this again.")
        return False

    any_ok = any(r[0] == "ok" for r in results.values())
    fake, blocked, unreachable = [], [], set()
    for (host, ip), sources in sorted(seen.items()):
        status, detail = results[host, ip]
        where = "%s -> %s (from %s)" % (host, ip, ", ".join(sorted(sources)))
        reference_bad = any(results[host, t][0] == "badcert" for t in trusted[host][:2])
        if ip in KNOWN_BAD:
            fake.append(where + ": " + KNOWN_BAD[ip])
        elif not ipaddress.ip_address(ip).is_global:
            blocked.append(where)
        elif status == "badcert" and not reference_bad:
            fake.append(where + ": " + detail)
        elif status == "noconnect":
            unreachable.add(host)

    known = any(ip in KNOWN_BAD for _, ip in seen)
    if fake and (known or (any_ok and portal != "portal")):
        danger(rep, "Real websites are being sent to fake servers", "\n".join(fake[:8]))
    elif not any_ok:
        bad = any(r[0] == "badcert" for r in results.values())
        if portal == "portal":
            pass  # expected until the login page is completed
        elif bad and ctx.cert_store_stats()["x509_ca"]:
            danger(rep, "Every secure website shows an untrusted certificate",
                   "Something may be intercepting your traffic. A wrong clock on this "
                   "device can also cause this.")
        else:
            rep.add(CAUTION, "Couldn't check website certificates",
                    "Sites were unreachable, or this Python has no root certificates.",
                    "Treat the network as unchecked. Try again, or use another Python install.")
        return False
    elif not fake:
        rep.add(OK, "Websites lead to the real servers",
                "%d sites tested, certificates valid" % len({h for h, _ in seen}))
    if blocked:
        rep.add(CAUTION, "Some sites point to a private or blocked address",
                "\n".join(blocked[:5]),
                "This can be an ad blocker, a parental filter or tampering. Ask the network's owner.")
    if unreachable and not fake:
        rep.add(INFO, "Some addresses couldn't be reached", ", ".join(sorted(unreachable)))
    if not any(trusted.values()):
        rep.add(INFO, "The trusted DNS comparison was blocked",
                "Certificates were still checked, so the result is less certain.")

    # The same issuer for unrelated sites means something is re-signing traffic
    issuers = collections.defaultdict(set)
    for (host, _), (status, issuer) in results.items():
        if status == "ok":
            issuers[issuer].add(host)
    total = len(set().union(*issuers.values()))
    if total >= 5 and len(issuers) == 1:
        rep.add(CAUTION, "Your secure traffic seems to be inspected",
                "All certificates were issued by: " + (next(iter(issuers)) or "unknown"),
                "This is normal for some antivirus and work devices. If this is neither, "
                "don't sign in to anything here.")
    return True


def check_dns_behaviour(rep, servers):
    # .com names this random don't exist, so any address returned is made up
    fake_name = "".join(random.choices(string.ascii_lowercase, k=22)) + ".com"
    # Ask up to three times, since a slow server may miss the first one
    replies = {s: next((r for r in (dns_query(s, fake_name) for _ in range(TRIES))
                        if r is not None), None) for s in servers}
    liars = [s for s, r in replies.items() if r]
    if liars:
        rep.add(CAUTION, "DNS invents answers for sites that don't exist", ", ".join(liars),
                "Some providers do this to show ads, but so do bad servers. "
                "Set your DNS to 1.1.1.1 or 8.8.8.8 to avoid it.")
    elif servers and None not in replies.values():
        rep.add(OK, "DNS doesn't invent answers")
    # 192.0.2.1 is reserved and never runs DNS, so a reply means interception
    if dns_query("192.0.2.1", "www.google.com", 2) is not None:
        rep.add(CAUTION, "The network intercepts DNS requests",
                "Changing the DNS on your device may have no effect here.",
                "Turn on encrypted DNS in your browser, or use a trusted VPN.")


def run_checks(extra_dns=()):
    rep = Report()
    gateway, servers = network_settings()
    servers = clean_ips(list(servers) + list(extra_dns))
    portal = captive_portal()
    check_wifi(rep)
    check_proxy(rep)
    check_dns_addresses(rep, servers)
    if portal == "portal":
        rep.add(CAUTION, "This network has a login page, or changes web pages",
                "Results aren't final until you've signed in to the network.",
                "Finish the network's login page, then run this again. Don't reuse a real "
                "password on it.")
    elif portal == "offline":
        rep.add(CAUTION, "The basic internet test failed", "",
                "Check that you're connected, then run this again.")
    complete = check_sites(rep, servers, make_context(), portal)
    if portal != "portal":
        check_dns_behaviour(rep, servers)

    if rep.has(DANGER):
        verdict, code = "DANGER - do not use this network", 2
    elif not complete or portal != "open":
        verdict, code = "NOT CHECKED - the test couldn't finish", 3
    elif rep.has(CAUTION):
        verdict, code = "CAUTION - usable, but read the notes below", 1
    else:
        verdict, code = "NO PROBLEMS FOUND - reasonable to use", 0
        rep.advice.append("Still never click past a certificate warning, on any network.")
    return {"verdict": verdict, "code": code, "gateway": gateway, "dns": servers,
            "findings": rep.findings, "advice": rep.advice}


# ---------- output ----------

def show(result, color):
    tint = {OK: "32", INFO: "36", CAUTION: "33", DANGER: "31;1"}

    def paint(text, code):
        return "\033[%sm%s\033[0m" % (code, text) if color else text

    print("\nWi-Fi safety check")
    print("Router: %s\n" % (result["gateway"] or "unknown"))
    for f in result["findings"]:
        print("%s %s" % (paint(("[%s]" % f["level"]).ljust(10), tint[f["level"]]), f["title"]))
        for line in f["detail"].splitlines():
            print("           " + line)
    print("\n" + paint("RESULT: " + result["verdict"],
                       {0: "32;1", 1: "33;1", 2: "31;1", 3: "33;1"}[result["code"]]))
    if result["advice"]:
        print("\nWhat to do:")
        for i, a in enumerate(result["advice"], 1):
            print(" %d. %s" % (i, a))
    print("\nThis catches common tampering. No quick test can prove a network is safe.\n")


def main():
    p = argparse.ArgumentParser(description="Check whether the current Wi-Fi looks safe to use.")
    p.add_argument("--json", action="store_true", help="print the result as JSON")
    p.add_argument("--no-color", action="store_true", help="plain text output")
    p.add_argument("--dns", action="append", default=[], metavar="IP",
                   help="also test this DNS server (can be repeated)")
    args = p.parse_args()
    if args.dns and len(clean_ips(args.dns)) != len(set(args.dns)):
        p.error("--dns needs a valid IP address")
    if not args.json:
        print("Checking this network, please wait...", flush=True)
    result = run_checks(args.dns)
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        color = sys.stdout.isatty() and not args.no_color and "NO_COLOR" not in os.environ
        if color and SYSTEM == "Windows":
            os.system("")  # turns on colours in older Windows consoles
        show(result, color)
    return result["code"]


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
