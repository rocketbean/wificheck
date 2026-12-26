import { readFileSync } from 'node:fs';
import vue from '@vitejs/plugin-vue';
import { defineConfig } from 'vite';

const { version } = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8'));

export default defineConfig({
  plugins: [vue()],
  clearScreen: false,
  define: { __VERSION__: JSON.stringify(version) },
  // The messages in ../locales are shared with the terminal version
  server: { port: 5183, strictPort: true, fs: { allow: ['..'] } },
});
