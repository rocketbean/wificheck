# Changelog

Changes that people using wificheck will notice, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com), and versions follow [Semantic Versioning](https://semver.org).

## Unreleased

## 0.1.0 - 2026-12-26

First version.

### Added

- Checks for tampered DNS, fake websites, insecure pages, inspected traffic, ARP spoofing, changed DNS
  servers, open Wi-Fi and proxies
- `--home`, which looks for risky features on your own router and lists connected devices
- Double-click installers and terminal versions for Windows, Mac and Linux
- Plain explanations of what a problem could mean, and a link to look up who owns a suspicious address
- `--safe` and `--ignore`, which tag unusual items you already know about, and `--marked` and `--unmark` to
  list and undo them
- An app for the menu bar or taskbar on Windows, Mac and Linux. It can check by itself when you change
  networks, and doesn't notify you about items you marked safe or ignored
- `--json`, which prints the result for other programs
- `--about`, which shows the version, author and links
- Support for translations. Only English is included so far
- Tests the IPv6 addresses of well-known sites too, and warns when a new device starts handling IPv6 traffic
- Warns when a Wi-Fi has the same name as one you used before but weaker protection. This doesn't work
  where the system hides the Wi-Fi name, as newer versions of macOS do
- The app looks for a new version once a day. You can install it, put it off or skip it
