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

Checks
  ✗ Websites          some lead to a server that isn't real
```

In the terminal the result is a green, yellow or red bar. Terminals that can't show ✓ and ✗ get
`[OK]` and `[X]`.

> **Status: early version.** Tested on macOS, Linux and Windows, but on Windows only on GitHub's
> test computers. They have no Wi-Fi, so Wi-Fi security detection there is untested.

## Install

Download the zip for your system from the Releases page and unzip it, or
[build the installers yourself](#build). Then:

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
| `wificheck --forget` | Forgets the networks it remembers |
| `wificheck --install` | Installs it for this user, from a copy you downloaded or built |
| `wificheck --uninstall` | Removes everything it installed |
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

## Limits

**OK is not a guarantee.** wificheck can't detect:

- someone capturing Wi-Fi traffic without changing it
- a copycat hotspot that doesn't tamper with anything
- attacks that aren't active during the check
- attacks on sites it doesn't test
- phishing, or malware on your computer

## Privacy

There are no reports, analytics or accounts. A check contacts:

- the DNS servers of the network you're on
- eight well-known sites, to test their certificates
- one Google page and one Apple page, to detect Wi-Fi login pages

It saves one small file on your computer with each router's hardware address and DNS servers.
`wificheck --forget` deletes it.

## How it works

`Install WiFi Check.cmd` and `Install WiFi Check.command` are **the same file** with two names,
because Windows and Mac open different file types. It holds a PowerShell part for Windows and a
Bash part for Mac and Linux, and each system runs only its own part. The build joins it from:

- `src/windows.ps1`, the Windows part
- `src/unix.sh`, the Mac and Linux part
- `src/launcher.cmd`, which starts the Windows part

[`python/wifi_check.py`](python/wifi_check.py) is a separate version for Python 3.8 or newer. It
has JSON output, but not the ARP, DNS history, HTTPS downgrade or home checks. To compare answers, it
also contacts Cloudflare or Google DNS.

## Build

You need [Node.js](https://nodejs.org) 20.15 or newer. There are no packages to install.

```bash
npm run build
```

This makes the files for Windows, Mac and Linux, whichever system you build on. They're saved in a
folder named after the version in `package.json`, such as `dist/0.1.0`:

| File | Use |
|---|---|
| `wificheck-windows.zip`, `wificheck-mac-linux.zip` | Installers to share. The Mac file can lose its permission to run if it's downloaded without the zip |
| `Install WiFi Check.cmd`, `Install WiFi Check.command` | The same installers, unzipped |
| `wificheck.cmd` (Windows), `wificheck` (Mac and Linux) | For the terminal. Checks the network without installing, or installs with `--install` |

To always use another folder instead of `dist`, change `outputDir` in `build.config.json`. To change
it once:

```bash
npm run build -- --out ~/Desktop/wificheck
```

## Contributing

Edit the files in `src`. A new check usually needs adding to both `windows.ps1` and `unix.sh`. Then
run `npm test` on Mac or Linux, or `npm run test:windows` on Windows. The Windows test installs WiFi
Check and removes it again. GitHub runs both on every push and pull request.

## Releasing

1. Raise `version` in `package.json` and push it to `main`.
2. On GitHub, open **Actions > Release** and select **Run workflow**. It runs the tests, builds the
   files and attaches them to a draft release.
3. Read the draft on the Releases page, add what changed, and publish it.

## License

[MIT](LICENSE)
