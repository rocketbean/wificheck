# wificheck

**Is this Wi-Fi safe to use?** Click an icon in your menu bar or taskbar, or type `wificheck` in a
terminal, and get a plain answer.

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
> test computers. They have no Wi-Fi, so Wi-Fi security detection there is untested. The app has only
> been used by hand on a Mac. On Windows and Linux, GitHub's test computers install it, open it and run a
> check.

## What it does

- Tests whether the network sends you to the real websites or to fake ones
- Looks for signs that someone is reading, changing or redirecting your traffic
- Tells you in plain words whether to use the Wi-Fi, and what to do if you shouldn't
- Explains what a problem could mean, and gives you a link to look up who owns a suspicious address
- Remembers each network's DNS servers, and warns you if they change
- Warns you when a Wi-Fi has the name of one you used before but weaker protection, or when a new device
  starts handling IPv6 traffic
- With the app, can check by itself when you change networks, and notify you if something is wrong
- With `--home`, looks for risky features on your own router and lists the devices connected to it

## What it doesn't do

- **It doesn't protect you.** It isn't a VPN, firewall or antivirus, and it doesn't block anything.
- **It doesn't fix anything.** Your network and router settings stay as they are.
- **It doesn't watch all the time.** The app can check when you join a network and when your computer
  wakes up. An attack that starts between two checks is missed until the next one.
- **It doesn't prove a network is safe.** It can't detect:
  - someone capturing Wi-Fi traffic without changing it
  - a copycat hotspot that doesn't tamper with anything and has the same kind of protection as the real one.
    Newer versions of macOS hide the Wi-Fi name, so it can't compare names there at all
  - attacks that aren't active during the check
  - attacks on sites it doesn't test
  - phishing, or malware on your computer

## Install

Download the app, the terminal version or both from the Releases page, or
[build them yourself](CONTRIBUTING.md#build). They do the same checks.

None of the downloads are signed, so your system may warn you about them. Read the code first, and if
you're on a work computer, ask your IT team.

### App

| System | Download | How |
|---|---|---|
| Windows | `WifiCheck-app-windows.exe` | Double-click it. It adds Microsoft's WebView2 if your PC doesn't have it |
| Mac | `WifiCheck-app-mac.dmg` | Open it and drag WifiCheck to Applications |
| Ubuntu, Debian | `WifiCheck-app-linux.deb` | `sudo apt install ./WifiCheck-app-linux.deb` |
| Other Linux | `WifiCheck-app-linux.AppImage` | Make it executable, then double-click it |

#### The first time you open it

Your computer warns you because the app isn't signed. Only continue if the file came from this project's
Releases page or from someone you trust.

**Mac**

1. Open WifiCheck from Applications. When macOS says it can't check the app, click **Done**.
2. Open **System Settings > Privacy & Security** and scroll down to the message about WifiCheck.
3. Click **Open Anyway**, then confirm with your password or Touch ID.

**Windows**

1. If you see "Windows protected your PC", click **More info**.
2. Click **Run anyway**.

You only do this once for each version. A work computer may not allow it at all, so ask your IT team.

#### Using it

Click the magnifying glass in your menu bar or taskbar to open the panel. Windows may keep it behind the
**^** arrow. On Linux, choose **Open WifiCheck** from the icon's menu. Some Linux desktops, such as GNOME,
only show these icons with an extension.

**Check automatically** is off until you turn it on. Then it checks when you join or change networks and
when your computer wakes up.

### Terminal version

Unzip the download for your system, then:

| System | How |
|---|---|
| Windows | Double-click `Install WifiCheck.cmd` |
| Mac | Double-click `Install WifiCheck.command` |
| Linux | Run `bash "Install WifiCheck.command"` |

Then use the **WifiCheck terminal** icon, or open a new terminal window and type `wificheck`.

On Linux, both versions need `curl` and `dig`. The terminal installer offers to add them if they're
missing, and the `.deb` adds them for you. With the AppImage, add them yourself.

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
| `wificheck --json` | Prints the result as JSON, for other programs |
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

When the result is CAUTION, the app shows **Mark safe** and **Ignore** under each unusual item, and the
terminal version numbers the items for `--safe` and `--ignore`. **Mark safe** means you
checked it and it's fine. **Ignore** means you only want to stop hearing about it.

```text
Checks
  ! Secure traffic    inspected by Office Filter  [marked safe]
```

- The item stays in your results with a tag, and the result is still CAUTION.
- A mark only counts for that router and those exact details. If the DNS server or device changes, the
  item shows without a tag again.
- You can't mark anything when the result is DO NOT USE.

The app doesn't notify you about marked items. The app and the terminal version share the same marks.

## Checks

| Check | Worst result |
|---|---|
| DNS sends well-known sites to servers without a valid certificate | DO NOT USE |
| A known malicious DNS or web server is in use | DO NOT USE |
| Sites are kept on insecure `http://` pages | DO NOT USE |
| All certificates come from one issuer, so traffic may be inspected | CAUTION |
| Another device may be posing as the router (ARP spoofing) | CAUTION |
| This router's DNS servers changed since the last check | CAUTION |
| A Wi-Fi has the name of one used before, but weaker protection | CAUTION |
| A new device handles this network's IPv6 traffic | CAUTION |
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

- App: it tells you when there's a new version, and you choose **Update now**, **Later** or **Skip this
  version**. An app installed from the `.deb` can't replace itself, so it opens the download page.
- Terminal version: download the new version and install it the same way. It replaces the old one.

Before the app installs an update, it checks that the update was signed with this project's own key.

### How do I remove it?

- Terminal version: type `wificheck --uninstall`. This also deletes the saved networks and marks that the
  app uses.
- App: first turn off **Open when I sign in** and quit it from its settings. Then remove it like any other
  app: drag it to the Trash on Mac, or uninstall it from Settings on Windows.

## Privacy

There are no reports, analytics or accounts. A check contacts:

- the DNS servers of the network you're on
- eight well-known sites, to test their certificates
- one Google page and one Apple page, to detect Wi-Fi login pages

The app also asks GitHub for the newest version once a day, unless the last check said not to use the
network. GitHub sees your IP address, as any website does. We only see how often each file was downloaded.
Turn off **Check for updates** in the settings to stop it.

The app contacts nothing else. To notice a new network, it reads your computer's own network settings
every five seconds.

It saves small files on your computer with the names and type of protection of the Wi-Fi networks you
checked, each router's hardware address, DNS servers and IPv6 routers, and with the items you
marked or could mark after the last check.
`wificheck --forget` deletes them.

If it finds a suspicious address, it shows a link to [ARIN](https://www.arin.net), one of the official
internet address registries. wificheck never contacts ARIN itself. If you open the link, ARIN sees your
IP address and the one you look up.

## How it works

`Install WifiCheck.cmd` and `Install WifiCheck.command` are **the same file** with two names,
because Windows and Mac open different file types. It holds a PowerShell part for Windows and a
Bash part for Mac and Linux, and each system runs only its own part. The build joins it from:

- `src/windows.ps1`, the Windows part
- `src/unix.sh`, the Mac and Linux part
- `src/launcher.cmd`, which starts the Windows part
- `locales/en.json`, the text people see, along with any translations next to it

The app in `app` contains that same file and runs it for every check, so the app and the terminal always
agree. It's made with [Tauri](https://tauri.app), and one source works on all three systems.

[`python/wifi_check.py`](python/wifi_check.py) is a separate version for Python 3.8 or newer. It
has JSON output, but not the ARP, DNS history, HTTPS downgrade, IPv6, Wi-Fi name or
home checks. To compare answers, it also contacts Cloudflare or Google DNS.

## Contributing

Bug reports, ideas and code are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build,
test and send a change. Please report security problems privately, as described in
[SECURITY.md](SECURITY.md).

## Author

Made by Nikko Mesina ([GitHub](https://github.com/rocketbean), [LinkedIn](https://www.linkedin.com/in/castmonkeys/)).

## License

[MIT](LICENSE)
