// Joins the files in src/ into one script that runs on Windows, Mac and Linux.
// With --app it also builds the app, for the system it runs on.
//   npm run build                      saves to <outputDir in build.config.json>/<version>
//   npm run build -- --out ~/Desktop   saves to ~/Desktop/<version> this time
//   npm run build:terminal             leaves out the app, which needs Rust
import { chmodSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { crc32 } from 'node:zlib';
import { buildApp } from './build-app.mjs';
import { checkKeys, insertBash, insertPowershell, loadMessages } from './messages.mjs';

const ROOT = fileURLToPath(new URL('..', import.meta.url));

const { values } = parseArgs({ options: { out: { type: 'string' }, app: { type: 'boolean' } } });

function outputDir() {
  // npm runs this from the project folder, and INIT_CWD is where the command was typed
  if (values.out !== undefined) return toPath(values.out, process.env.INIT_CWD ?? process.cwd(), '--out');

  const config = JSON.parse(readFileSync(join(ROOT, 'build.config.json'), 'utf8'));
  return toPath(config.outputDir, ROOT, 'outputDir in build.config.json');
}

function version() {
  const { version } = JSON.parse(readFileSync(join(ROOT, 'package.json'), 'utf8'));
  if (!/^\d+\.\d+\.\d+[\w.+-]*$/.test(version)) throw new Error('version in package.json must look like 1.2.3');
  return version;
}

function toPath(value, base, setting) {
  if (typeof value !== 'string' || !value.trim()) throw new Error(`${setting} needs a folder path`);
  return resolve(base, value.replace(/^~(?=$|[/\\])/, homedir()));
}

function source(name) {
  const text = readFileSync(join(ROOT, 'src', name), 'utf8').replaceAll('\r\n', '\n');
  const line = text.split('\n').findIndex((l) => /[^\t\x20-\x7e]/.test(l)) + 1;
  // Windows PowerShell 5.1 misreads other characters in a script without a byte order mark
  if (line) throw new Error(`src/${name}:${line} has a character that isn't plain ASCII`);
  return text;
}

function appSources() {
  const folder = join(ROOT, 'app/src');
  return Object.fromEntries(readdirSync(folder).filter((name) => /\.(vue|js)$/.test(name))
    .map((name) => [`app/src/${name}`, readFileSync(join(folder, name), 'utf8')]));
}

// Bash skips everything up to CMDBLOCK, and Windows stops at the exit above it.
// The Windows part needs CRLF line endings, and the first line and the Bash part need LF.
function combine() {
  const languages = loadMessages(join(ROOT, 'locales'));
  const powershell = source('windows.ps1');
  const bash = source('unix.sh').replace(/^#!.*\n/, '');
  checkKeys(languages.en, { 'src/windows.ps1': powershell, 'src/unix.sh': bash, ...appSources() });

  const windows = [
    source('launcher.cmd'),
    '#== WINDOWS START (PowerShell, built in to Windows 10 and 11)\n',
    insertPowershell(powershell, languages),
    '#== WINDOWS END\n',
  ].join('');
  return `: << 'CMDBLOCK'\n${windows.replaceAll('\n', '\r\n')}CMDBLOCK\n${insertBash(bash, languages)}`;
}

// A zip with one uncompressed file. Written here because the Mac file must stay
// executable after unzipping, and zip tools on Windows don't record that.
function zip(name, content) {
  const data = Buffer.from(content);
  const fileName = Buffer.from(name);
  const shared = Buffer.alloc(26);          // the fields both headers have in common
  shared.writeUInt16LE(20, 0);              // zip version needed
  shared.writeUInt16LE(0x21, 8);            // date: 1 Jan 1980, so equal sources give equal zips
  shared.writeUInt32LE(crc32(data), 10);
  shared.writeUInt32LE(data.length, 14);    // compressed size
  shared.writeUInt32LE(data.length, 18);    // original size
  shared.writeUInt16LE(fileName.length, 22);

  const local = Buffer.concat([Buffer.from('PK\x03\x04'), shared, fileName, data]);

  const attributes = Buffer.alloc(14);
  attributes.writeUInt32LE((0o100755 << 16) >>> 0, 6);   // a regular file, executable
  const madeOnUnix = Buffer.from([20, 3]);
  const directory = Buffer.concat([Buffer.from('PK\x01\x02'), madeOnUnix, shared, attributes, fileName]);

  const end = Buffer.alloc(22);
  end.write('PK\x05\x06', 'latin1');
  end.writeUInt16LE(1, 8);
  end.writeUInt16LE(1, 10);
  end.writeUInt32LE(directory.length, 12);
  end.writeUInt32LE(local.length, 16);
  return Buffer.concat([local, directory, end]);
}

try {
  const number = version();
  const out = join(outputDir(), number);
  const script = combine().replaceAll('@VERSION@', number);
  mkdirSync(out, { recursive: true });
  // The script installs itself when its name starts with "Install", and checks the network otherwise
  const files = {
    'Install WifiCheck.cmd': script,
    'Install WifiCheck.command': script,
    'wificheck.cmd': script,
    wificheck: script,
    'wificheck-windows.zip': zip('Install WifiCheck.cmd', script),
    'wificheck-mac-linux.zip': zip('Install WifiCheck.command', script),
  };
  console.log(`Saved to ${out}`);
  for (const [name, content] of Object.entries(files)) {
    writeFileSync(join(out, name), content);
    if (!name.endsWith('.zip')) chmodSync(join(out, name), 0o755);
    console.log(`  ${name}`);
  }
  if (values.app) {
    console.log('\nBuilding the app. The first time takes several minutes...');
    for (const name of buildApp(join(ROOT, 'app'), out)) console.log(`  ${name}`);
    console.log('An app can only be built on its own system. GitHub builds the ones for Windows, Mac and Linux.');
  }
} catch (error) {
  console.error(`Build failed: ${error.message}`);
  process.exitCode = 1;
}
