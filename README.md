# wificheck

**Is this Wi-Fi safe to use?** Double-click an icon, or type `wificheck`, and get a plain answer.

Works on Windows 10/11, macOS and Linux. It needs no admin rights on Windows and Mac, and no account.

```text
Checking this network. This takes about 10 to 30 seconds...

  ✓  OK - NO PROBLEMS FOUND

You can use this Wi-Fi. Never click past a security warning, on any Wi-Fi.

Checks
  ✓ Wi-Fi             encrypted (WPA2_PSK)
  ✓ Websites          lead to the real servers (36 addresses tested)
  ✓ Secure traffic    no sign of inspection
  ✓ Secure pages      sites switch to https (4 tested)
  ✓ Router            no sign of a fake one
  ✓ DNS settings      same as last time
  - Listening risk    medium, people with the password may capture traffic

Details for IT
  DNS servers       192.168.1.1
```

On a network with tampered DNS, it tells you what to do first:

```text
  ✗  DO NOT USE THIS WI-FI

What to do
  1. Disconnect now. Use your phone's hotspot instead.
  2. Don't sign in to anything here.
  3. Tell IT and send them a photo of this window.
  4. If you clicked past a security warning here, tell IT that too.

What this could mean
  - Some websites lead to the wrong server here. Whoever runs it could
    show you fake sign-in pages.

Checks
  ✗ Websites          some lead to a server that isn't real
```

In the terminal the result is a green, yellow or red bar. Terminals that can't show ✓ and ✗ get
`[OK]` and `[X]`.

> **Status: early version.** Tested on macOS, Linux and Windows, but on Windows only on GitHub's
> test computers. They have no Wi-Fi, so Wi-Fi security detection there is untested.

## What it does

- Tests whether the network sends you to the real websites or to fake ones
- Looks for signs that someone is reading, changing or redirecting your traffic
- Tells you in plain words whether to use the Wi-Fi, and what to do if you shouldn't
- Explains what a problem could mean, and gives you a link to look up who owns a suspicious address
- Remembers each network's DNS servers, and warns you if they change
- With `--home`, looks for risky features on your own router and lists the devices connected to it

## What it doesn't do

- **It doesn't protect you.** It isn't a VPN, firewall or antivirus, and it doesn't block anything.
- **It doesn't fix anything.** Your network and router settings stay as they are.
- **It doesn't keep watching.** It checks once each time you run it.
- **It doesn't prove a network is safe.** It can't detect:
  - someone capturing Wi-Fi traffic without changing it
  - a copycat hotspot that doesn't tamper with anything
  - attacks that aren't active during the check
  - attacks on sites it doesn't test
  - phishing, or malware on your computer

## Install

Download the zip for your system from the Releases page and unzip it, or
[build the installers yourself](CONTRIBUTING.md#build). Then:

| System | How |
|---|---|
| Windows | Double-click `Install WiFi Check.cmd` |
| Mac | Double-click `Install WiFi Check.command` |
| Linux | Run `bash "Install WiFi Check.command"` |

Then use the **WiFi Check** icon, or open a new terminal window and type `wificheck`.

The installers aren't signed, so your system may warn you about them. Read the code first, and if
you're on a work computer, ask your IT team.

On Linux, the check needs `curl` and `dig`. If one is missing, the installer offers to add it.

## Commands

| Command | What it does |
|---|---|
| `wificheck` | Checks the network you're on |
| `wificheck --home` | Checks your own router for risky features and lists connected devices |
| `wificheck --safe 1` | Marks item 1 from the last check as safe |
| `wificheck --ignore 1` | Ignores item 1 from the last check |
| `wificheck --marked` | Lists what you marked |
| `wificheck --unmark 1` | Undoes mark 1 in that list. Use `all` for all of them |
| `wificheck --forget` | Forgets the networks it remembers and what you marked |
| `wificheck --install` | Installs it for this user, from a copy you downloaded or built |
| `wificheck --uninstall` | Removes everything it installed |
| `wificheck --version` | Shows the version |
| `wificheck --about` | Shows the version, author and links |
| `wificheck 1.2.3.4` | Also tests the DNS server at that address |

Only use `--home` on a network you own or look after. It contacts every address on the local
network, and asks you to confirm first.

## Results

| Result | Exit code | Meaning |
|---|---|---|
| OK | 0 | None of the problems below were found |
| PARTLY CHECKED | 0 | Nothing found, but a missing tool meant skipping part of the check |
| CAUTION | 1 | Something is unusual. It may have a normal cause |
| DO NOT USE THIS WI-FI | 2 | Strong signs of tampering |
| COULD NOT CHECK | 3 | No internet, a login page, or something is missing |

### Mark something safe or ignore it

When the result is CAUTION, wificheck numbers the unusual items at the end. **Mark safe** means you
checked it and it's fine. **Ignore** means you only want to stop hearing about it.

```text
Checks
  ! Secure traffic    inspected by Office Filter  [marked safe]
```

- The item stays in your results with a tag, and the result is still CAUTION.
- A mark only counts for that router and those exact details. If the DNS server or device changes, the
  item shows without a tag again.
- You can't mark anything when the result is DO NOT USE.

For now, marking only adds the tag. It's meant for a background version that isn't built yet, where
marked items won't send notifications.

## Checks

| Check | Worst result |
|---|---|
| DNS sends well-known sites to servers without a valid certificate | DO NOT USE |
| A known malicious DNS or web server is in use | DO NOT USE |
| Sites are kept on insecure `http://` pages | DO NOT USE |
| All certificates come from one issuer, so traffic may be inspected | CAUTION |
| Another device may be posing as the router (ARP spoofing) | CAUTION |
| This router's DNS servers changed since the last check | CAUTION |
| DNS makes up answers for sites that don't exist | CAUTION |
| Well-known sites point to private addresses | CAUTION |
| Wi-Fi is open or uses WEP | CAUTION |
| A proxy is set | CAUTION |
| The computer's own firewall is off | Tip only |

## FAQ

### Does OK mean I'm safe?

It means none of the problems in the table above were found. Keep your usual habits, and never click
past a security warning.

### It says DO NOT USE on my own home Wi-Fi. What now?

Use your phone's hotspot for now. Someone may have changed the DNS servers in your router. Ask your
internet provider for help, or sign in to the router and check the DNS settings under LAN or DHCP.
Then change the router's admin password.

### Why does it say CAUTION when everything seems fine?

Some of these signs have normal causes. Work computers and some antivirus programs inspect secure
traffic, and turning a VPN on or off changes your DNS servers. The result explains what it found.

### Should I turn off my VPN first?

Yes, if you want to check the Wi-Fi itself. With a VPN on, much of the result describes the VPN.

### Why does Windows or Mac warn me about the installer?

It isn't signed, because signing certificates cost money. You can read the code, or
[build it yourself](CONTRIBUTING.md#build).

### Can it tell me where an attacker is?

No. The lookup link shows which company registered the address, often a hosting company that rents out
servers. The person behind the attack may be somewhere else.

### Does it send my data anywhere?

No. [Privacy](#privacy) lists everything it contacts.

### Does it work on phones?

No, only on Windows, Mac and Linux computers.

### Can I use it in another language?

Only English is included so far. Once a translation is added, wificheck uses your system's language,
or the one you set in `WIFICHECK_LANG`. [CONTRIBUTING.md](CONTRIBUTING.md#translate) explains how to
add one.

### How do I update it?

Download the new version and run its installer. It replaces the old one.

### How do I remove it?

Type `wificheck --uninstall`.

## Privacy

There are no reports, analytics or accounts. A check contacts:

- the DNS servers of the network you're on
- eight well-known sites, to test their certificates
- one Google page and one Apple page, to detect Wi-Fi login pages

It saves small files on your computer with each router's hardware address and DNS servers, and with the
items you marked or could mark after the last check.
`wificheck --forget` deletes them.

If it finds a suspicious address, it shows a link to [ARIN](https://www.arin.net), one of the official
internet address registries. wificheck never contacts ARIN itself. If you open the link, ARIN sees your
IP address and the one you look up.

## How it works

`Install WiFi Check.cmd` and `Install WiFi Check.command` are **the same file** with two names,
because Windows and Mac open different file types. It holds a PowerShell part for Windows and a
Bash part for Mac and Linux, and each system runs only its own part. The build joins it from:

- `src/windows.ps1`, the Windows part
- `src/unix.sh`, the Mac and Linux part
- `src/launcher.cmd`, which starts the Windows part
- `locales/en.json`, the text people see, along with any translations next to it

[`python/wifi_check.py`](python/wifi_check.py) is a separate version for Python 3.8 or newer. It
has JSON output, but not the ARP, DNS history, HTTPS downgrade or home checks. To compare answers, it
also contacts Cloudflare or Google DNS.

## Contributing

Bug reports, ideas and code are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build,
test and send a change. Please report security problems privately, as described in
[SECURITY.md](SECURITY.md).

## Author

Made by Nikko Mesina ([GitHub](https://github.com/rocketbean)).

## License

[MIT](LICENSE)
