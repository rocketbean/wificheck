# Contributing to wificheck

Thanks for helping. Small fixes can go straight to a pull request. For a new check or a bigger change,
open an issue first so we can agree on it before you spend time on it.

By taking part, you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to help without coding

- Run it on a real Windows PC and report what happened. Automatic tests can't cover double-clicking or
  Wi-Fi detection there.
- Report a wrong result, in either direction.
- [Translate](#translate) it into your language.
- Tell us where the wording confused you or someone you gave it to.

## Build

Install these first. People who install the finished files don't need them.

- [Node.js](https://nodejs.org) 20.19 or newer
- [Rust](https://rustup.rs) and the [tools Tauri needs](https://tauri.app/start/prerequisites/) on your
  system, for the app. The terminal version doesn't need them

| Command | What it makes |
|---|---|
| `npm run build` | The terminal version for all three systems, and the app for the system you're on |
| `npm run build:terminal` | Only the terminal version. It takes a second and needs no packages |

The files are saved in a folder named after the version in `package.json`, such as `dist/0.1.0`:

| File | Use |
|---|---|
| `wificheck-windows.zip`, `wificheck-mac-linux.zip` | Installers to share. The Mac file can lose its permission to run if it's downloaded without the zip |
| `Install WifiCheck.cmd`, `Install WifiCheck.command` | The same installers, unzipped |
| `WifiCheck-app-mac.dmg`, `WifiCheck-app-windows.exe`, `WifiCheck-app-linux.deb`, `WifiCheck-app-linux.AppImage` | The app. You get the ones for your system |
| `wificheck.cmd` (Windows), `wificheck` (Mac and Linux) | For the terminal. Checks the network without installing, or installs with `--install` |

To always use another folder instead of `dist`, change `outputDir` in `build.config.json`. To change
it once:

```bash
npm run build -- --out ~/Desktop/wificheck
```

### The app

An app can only be built on its own system: the `.dmg` on a Mac, the `.exe` on Windows, and the `.deb` and
`.AppImage` on Linux. GitHub builds all of them for each pull request that changes the app, and installs
and opens the Windows and Linux ones. You can download them from the **App** workflow run.

On a Mac, the `.dmg` works only on Macs with the same kind of processor as yours, unless you run this once:

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
```

To work on the app, run `npm install` in the `app` folder. Then:

| Command, in `app` | What it does |
|---|---|
| `npm run dev` | Runs the app and reloads the panel as you edit |
| `npm run preview` | Shows the panel in a browser with made-up results. Add `?state=caution`, `danger`, `login`, `offline`, `failed`, `checking`, `new`, `update` or `update-by-hand` to the address |
| `npm run web:build`, then `cargo test` in `src-tauri` | Runs the app's tests |

The panel is in `app/src`, and the tray icon, network watching and notifications are in
`app/src-tauri/src`. The checks aren't in either: they belong in `src`, and the app reads them with
`wificheck --json`.

## Change the code

1. Fork the repository and create a [branch](#branches).
2. Edit the files in `src`. The files in `dist` are generated, so changes there are lost.
   - `src/windows.ps1` is the Windows part.
   - `src/unix.sh` is the Mac and Linux part.
   - `src/launcher.cmd` starts the Windows part.
3. Run the tests: `npm test` on Mac or Linux, or `npm run test:windows` on Windows. The Windows test
   installs WifiCheck and removes it again.
4. Open a pull request with a [clear title](#commits-and-pull-request-titles). GitHub runs the tests on
   all three systems.

### Things to know

- A new check usually needs adding to both `windows.ps1` and `unix.sh`. If you can only write one, say
  so in the pull request.
- Add a test for each new result. `tests/test.sh` replaces network commands with stand-ins, so tests
  don't need a bad network.
- The Windows part must work in PowerShell 5.1, and the Mac part in Bash 3.2. Both come with the system.
- Use plain ASCII in `src`. The build stops if it finds anything else.
- Don't add tools that people have to install.
- `--json` is what the app reads. If you change it, update the app too.
- Put text that people see in `locales/en.json`, and use its key in the code, as in
  `check ok label.router finding.routerOk`. The build stops if a key is missing or unused.
- Write messages for someone who has never heard of DNS. Technical details belong under
  "Details for IT".
- Say what an attacker *could* do, and don't claim it happened. Add an explanation under `meaning` in
  `locales/en.json` for each new problem.
- For a new CAUTION, save what it depends on, such as the DNS server, with `detail` in `unix.sh` and
  `Add-Detail` in `windows.ps1`. If that changes, a mark on the item stops counting.
- Prefer CAUTION when a sign can have a normal cause. DO NOT USE is for strong evidence of tampering.

### Translate

1. Copy `locales/en.json` to a file named after the language code, such as `fr.json` or `pt-BR.json`.
2. Translate the text on the right of each line. Keep the keys on the left, and keep placeholders such
   as `{count}` exactly as they are. You can move them within the sentence.
3. Delete any line you haven't translated. It shows in English until someone translates it.
4. Run `npm run build`. It stops if a key or placeholder is wrong, and counts what's left to translate.
5. Try it: `WIFICHECK_LANG=fr ./dist/0.1.0/wificheck` on Mac or Linux. In PowerShell on Windows, run
   `$env:WIFICHECK_LANG = 'fr'` first, then `.\dist\0.1.0\wificheck.cmd`.

People decide whether to trust a network from this text, so ask another speaker of the language to
read it before you send it. Keep labels under 17 characters so the columns line up. Columns can still
be uneven in languages with wide characters, such as Japanese.

A few messages stay in English: errors shown before the language is known, and error text that comes
from Windows. The Python version isn't translated.

### Adding a malicious address

The list is in `src/windows.ps1`, `src/unix.sh` and `python/wifi_check.py`. In the pull request, say
when you saw the address and what it did. Addresses change owners, so old entries can become wrong.

## Branches

`main` should always be ready to release. Every change, including the maintainers' own, goes through a
short-lived branch and a pull request. There are no long-lived development or release branches.

Name the branch after the kind of change:

| Branch | For |
|---|---|
| `feat/captive-portal-check` | A new feature or check |
| `fix/windows-exit-code` | A bug fix |
| `docs/faq` | Documentation |
| `chore/update-actions` | Builds, tests and upkeep |

## Commits and pull request titles

Pull requests are squashed into one commit when they're merged, and the pull request title becomes the
commit message. The title must follow [Conventional Commits](https://www.conventionalcommits.org):

```text
feat: warn when the network blocks HTTPS
fix(windows): return the right exit code after an uninstall
feat!: rename --home to --router
```

- The types are `feat`, `fix`, `docs`, `test`, `refactor`, `build`, `ci` and `chore`.
- The part in brackets is optional, and says which area changed.
- `!` marks a change that breaks something people rely on, such as a command or an exit code.

GitHub checks the title. Commits inside your branch can be worded however you like.

If people using wificheck will notice the change, add a line under **Unreleased** in `CHANGELOG.md`.

## Versions

Versions follow [Semantic Versioning](https://semver.org), and each release has a tag such as `v0.1.0`.

| Change | From 1.0.0 | Before 1.0.0 |
|---|---|---|
| Breaks a command, exit code or file location | 1.4.2 to 2.0.0 | 0.4.2 to 0.5.0 |
| New feature or check | 1.4.2 to 1.5.0 | 0.4.2 to 0.5.0 |
| Bug fix | 1.4.2 to 1.4.3 | 0.4.2 to 0.4.3 |

Published versions and their tags never change. If one has a problem, release a new version.

## Releasing

For maintainers:

1. On a branch such as `chore/release-0.2.0`, set the new `version` in `package.json`. In
   `CHANGELOG.md`, move the **Unreleased** lines under a heading such as `## 0.2.0 - 2027-01-31`.
2. Open a pull request titled `chore: release 0.2.0` and merge it.
3. On GitHub, open **Actions > Release** and select **Run workflow**. It runs the tests, builds the
   files, and makes a draft release with that version's changelog as the notes.
4. Read the draft on the Releases page.
5. Run `npm run share-release`. It copies the draft to
   [wificheck-downloads](https://github.com/rocketbean/wificheck-downloads), a public repository that has
   only the finished files.
6. Publish the draft there. This is what tells every installed app about the new version, so try the
   files first. Then publish the draft here, which creates the tag.

`npm run downloads` shows how often each file was downloaded. GitHub counts them, and the app reports nothing.

If you run the workflow again before publishing, it replaces the draft, including any edits you made
to the notes on GitHub.

### The update key

The app only installs updates signed with the project's private key. Set it up once:

1. In `app`, run `npx tauri signer generate -w ~/wificheck-update.key` and leave the password empty.
2. Copy the text in `~/wificheck-update.key.pub` to `pubkey` in `app/src-tauri/tauri.conf.json`.
3. Run `gh secret set TAURI_SIGNING_PRIVATE_KEY < ~/wificheck-update.key`.
4. Keep `wificheck-update.key` somewhere safe, such as a password manager, and never commit it.

If the key is lost, installed apps can't be updated anymore, and people have to install the next version
by hand. If someone else gets it, they could sign a fake update. Without a public key, the app doesn't
look for updates, and the settings don't mention them.
