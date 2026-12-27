// Writes latest.json, which the app reads to find a new version.
// Usage: node scripts/update-file.mjs <version> <folder with the apps and their .sig files> <notes file>
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const FILES = {
  'darwin-aarch64': 'WifiCheck-app-mac.app.tar.gz',
  'darwin-x86_64': 'WifiCheck-app-mac.app.tar.gz',   // one app for both processors
  'windows-x86_64': 'WifiCheck-app-windows.exe',
  'linux-x86_64': 'WifiCheck-app-linux.AppImage',
};

const [version, folder, notesFile] = process.argv.slice(2);
const address = `https://github.com/rocketbean/wificheck-downloads/releases/download/v${version}`;
const platforms = Object.fromEntries(Object.entries(FILES).map(([system, file]) => [system, {
  signature: readFileSync(join(folder, `${file}.sig`), 'utf8').trim(),
  url: `${address}/${file}`,
}]));
// The changelog wraps long lines, and the app's panel is narrower than that
const notes = readFileSync(notesFile, 'utf8').trim().replace(/\n {2,}(?=\S)/g, ' ');
writeFileSync(join(folder, 'latest.json'), JSON.stringify({ version, notes, pub_date: new Date().toISOString(), platforms }, null, 2));
