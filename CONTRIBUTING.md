# Contributing to wificheck

Thanks for helping. Small fixes can go straight to a pull request. For a new check or a bigger change,
open an issue first so we can agree on it before you spend time on it.

By taking part, you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to help without coding

- Run it on a real Windows PC and report what happened. Automatic tests can't cover double-clicking or
  Wi-Fi detection there.
- Report a wrong result, in either direction.
- Tell us where the wording confused you or someone you gave it to.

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

## Change the code

1. Fork the repository and create a branch.
2. Edit the files in `src`. The files in `dist` are generated, so changes there are lost.
   - `src/windows.ps1` is the Windows part.
   - `src/unix.sh` is the Mac and Linux part.
   - `src/launcher.cmd` starts the Windows part.
3. Run the tests: `npm test` on Mac or Linux, or `npm run test:windows` on Windows. The Windows test
   installs WiFi Check and removes it again.
4. Open a pull request. GitHub runs the tests on all three systems.

### Things to know

- A new check usually needs adding to both `windows.ps1` and `unix.sh`. If you can only write one, say
  so in the pull request.
- Add a test for each new result. `tests/test.sh` replaces network commands with stand-ins, so tests
  don't need a bad network.
- The Windows part must work in PowerShell 5.1, and the Mac part in Bash 3.2. Both come with the system.
- Use plain ASCII in `src`. The build stops if it finds anything else.
- Don't add tools that people have to install.
- Write messages for someone who has never heard of DNS. Technical details belong under
  "Details for IT".
- Prefer CAUTION when a sign can have a normal cause. DO NOT USE is for strong evidence of tampering.

### Adding a malicious address

The list is in `src/windows.ps1`, `src/unix.sh` and `python/wifi_check.py`. In the pull request, say
when you saw the address and what it did. Addresses change owners, so old entries can become wrong.

## Releasing

For maintainers:

1. Raise `version` in `package.json`, update `CHANGELOG.md`, and push both to `main`.
2. On GitHub, open **Actions > Release** and select **Run workflow**. It runs the tests, builds the
   files and attaches them to a draft release.
3. Read the draft on the Releases page, add what changed, and publish it.

