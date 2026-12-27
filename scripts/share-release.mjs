// Copies a draft release from this repository to the public downloads repository, as a draft.
// People and the app only see it once you publish that draft.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const FROM = 'rocketbean/wificheck';
const TO = 'rocketbean/wificheck-downloads';
const tag = `v${JSON.parse(readFileSync(new URL('../package.json', import.meta.url))).version}`;
const gh = (...args) => execFileSync('gh', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });

const existing = JSON.parse(gh('release', 'list', '--repo', TO, '--limit', '100', '--json', 'tagName')).some((release) => release.tagName === tag);
if (existing) {
  console.error(`${TO} already has ${tag}. Delete it there first if it's an old draft.`);
  process.exit(1);
}

const folder = mkdtempSync(join(tmpdir(), 'wificheck-'));
try {
  const { body } = JSON.parse(gh('release', 'view', tag, '--repo', FROM, '--json', 'body'));
  gh('release', 'download', tag, '--repo', FROM, '--dir', folder);
  const files = readdirSync(folder);
  if (!files.includes('latest.json')) {
    console.error(`The ${tag} draft has no latest.json, so the app couldn't update to it. Add the signing key, then run the Release workflow again.`);
    process.exit(1);
  }
  const notes = join(folder, '.notes.md');
  writeFileSync(notes, body);
  console.log(gh('release', 'create', tag, '--repo', TO, '--draft', '--title', `WifiCheck ${tag.slice(1)}`, '--notes-file', notes,
    ...files.map((file) => join(folder, file))).trim());
} finally {
  rmSync(folder, { recursive: true, force: true });
}
