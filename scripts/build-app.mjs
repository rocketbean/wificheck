// Builds the app in app/ for this system and copies its installers next to the terminal version.
import { execFileSync } from 'node:child_process';
import { copyFileSync, existsSync, readdirSync, rmSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, delimiter, join } from 'node:path';

const SYSTEMS = {
  darwin: { bundles: 'dmg', files: { '.dmg': 'WifiCheck-app-mac.dmg' } },
  win32: { bundles: 'nsis', files: { '.exe': 'WifiCheck-app-windows.exe' } },
  linux: { bundles: 'deb,appimage', files: { '.deb': 'WifiCheck-app-linux.deb', '.AppImage': 'WifiCheck-app-linux.AppImage' } },
};

// One app for Apple and Intel Macs, if Rust can build for both
function macTarget(path) {
  if (process.platform !== 'darwin') return undefined;
  let installed = '';
  try {
    installed = execFileSync('rustup', ['target', 'list', '--installed'], { encoding: 'utf8', env: { ...process.env, PATH: path } });
  } catch { /* Rust was installed another way, so build for this Mac only */ }
  if (installed.includes('aarch64-apple-darwin') && installed.includes('x86_64-apple-darwin')) return 'universal-apple-darwin';
  console.log('This .dmg will only work on Macs with the same kind of processor as this one. To support both, run:');
  console.log('  rustup target add aarch64-apple-darwin x86_64-apple-darwin');
  return undefined;
}

export function buildApp(folder, out) {
  const system = SYSTEMS[process.platform];
  if (!system) throw new Error(`the app can't be built on ${process.platform}. Use npm run build:terminal`);

  // Rust's installer puts cargo here, and a terminal that was already open doesn't know it yet
  const path = `${process.env.PATH}${delimiter}${join(homedir(), '.cargo', 'bin')}`;
  // CI stops the Mac build from opening Finder windows to arrange the .dmg
  const run = (command, args) => execFileSync(command, args, {
    cwd: folder, stdio: ['ignore', 'ignore', 'inherit'], env: { ...process.env, PATH: path, CI: 'true' },
  });

  try { run('cargo', ['--version']); } catch {
    throw new Error('the app needs Rust, from https://rustup.rs. The terminal version is ready. To build only that, use npm run build:terminal');
  }
  if (!existsSync(join(folder, 'node_modules'))) {
    if (!process.env.npm_execpath) throw new Error('run npm install in the app folder first');
    run(process.execPath, [process.env.npm_execpath, 'ci']);
  }

  const target = macTarget(path);
  const bundle = join(folder, 'src-tauri/target', target ?? '', 'release/bundle');
  rmSync(bundle, { recursive: true, force: true });   // installers of earlier versions
  run(process.execPath, [join(folder, 'node_modules/@tauri-apps/cli/tauri.js'), 'build', '--bundles', system.bundles,
    ...(target ? ['--target', target] : [])]);

  const built = readdirSync(bundle, { recursive: true });
  return Object.entries(system.files).map(([extension, name]) => {
    // The AppImage folder also has the tools that built it
    const file = built.find((path) => basename(path).startsWith('WifiCheck_') && path.endsWith(extension));
    if (!file) throw new Error(`the app build made no ${extension} file`);
    copyFileSync(join(bundle, file), join(out, name));
    return name;
  });
}
