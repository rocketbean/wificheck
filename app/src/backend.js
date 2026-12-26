// Everything the panel asks of the Rust side. `npm run preview` has no Rust side,
// so it shows sample results in a browser: ?state=ok, caution, danger, login, checking or new
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { sampleState } from './samples.js';

const preview = import.meta.env.DEV && !('__TAURI_INTERNALS__' in window);

export function send(command, values) {
  if (preview) return Promise.resolve(command === 'get_state' ? sampleState() : null);
  return invoke(command, values);
}

export function onState(handler) {
  if (!preview) listen('state', (event) => handler(event.payload));
}
