// Joins the files in src/ into one script that runs on Windows, Mac and Linux.
//   npm run build                      saves to outputDir in build.config.json
//   npm run build -- --out ~/Desktop   saves somewhere else this time
import { chmodSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { crc32 } from 'node:zlib';

const ROOT = fileURLToPath(new URL('..', import.meta.url));

function outputDir() {
  const { values } = parseArgs({ options: { out: { type: 'string' } } });
  // npm runs this from the project folder, and INIT_CWD is where the command was typed
  if (values.out !== undefined) return toPath(values.out, process.env.INIT_CWD ?? process.cwd(), '--out');

  const config = JSON.parse(readFileSync(join(ROOT, 'build.config.json'), 'utf8'));
  return toPath(config.outputDir, ROOT, 'outputDir in build.config.json');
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

// Bash skips everything up to CMDBLOCK, and Windows stops at the exit above it.
// The Windows part needs CRLF line endings, and the first line and the Bash part need LF.
function combine() {
  const windows = [
    source('launcher.cmd'),
    '#== WINDOWS START (PowerShell, built in to Windows 10 and 11)\n',
    source('windows.ps1'),
    '#== WINDOWS END\n',
  ].join('');
  const unix = source('unix.sh').replace(/^#!.*\n/, '');
  return `: << 'CMDBLOCK'\n${windows.replaceAll('\n', '\r\n')}CMDBLOCK\n${unix}`;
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
  const out = outputDir();
  const script = combine();
  mkdirSync(out, { recursive: true });
  for (const [name, archive] of [
    ['Install WiFi Check.cmd', 'wificheck-windows.zip'],
    ['Install WiFi Check.command', 'wificheck-mac-linux.zip'],
  ]) {
    writeFileSync(join(out, name), script);
    chmodSync(join(out, name), 0o755);
    writeFileSync(join(out, archive), zip(name, script));
    console.log(`${join(out, name)}\n${join(out, archive)}`);
  }
} catch (error) {
  console.error(`Build failed: ${error.message}`);
  process.exitCode = 1;
}
