// Everything the panel asks of the Rust side. `npm run preview` has no Rust side,
// so it acts out sample results in a browser: ?state=ok, caution, danger, login, offline, failed,
// checking, new, update or update-by-hand
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { answer, onSampleState } from './samples.js';

const preview = import.meta.env.DEV && !('__TAURI_INTERNALS__' in window);

export function send(command, values) {
  if (preview) return answer(command, values);
  return invoke(command, values);
}

export function onState(handler) {
  if (preview) onSampleState(handler);
  else listen('state', (event) => handler(event.payload));
}
