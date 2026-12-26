// Builds the check script and puts it where the app is packaged from.
// The same file runs on Windows, Mac and Linux.
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../..', import.meta.url));
const resources = join(root, 'app/src-tauri/resources');
const built = join(resources, 'built');
const { version } = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8'));

mkdirSync(resources, { recursive: true });
execFileSync(process.execPath, [join(root, 'scripts/build.mjs'), '--out', built], { stdio: ['ignore', 'ignore', 'inherit'] });
copyFileSync(join(built, version, 'wificheck.cmd'), join(resources, 'wificheck.cmd'));
rmSync(built, { recursive: true });
