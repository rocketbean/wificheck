// Made-up results for `npm run preview`. The addresses are reserved for documentation.
const check = (status, finding, label, text, extra = {}) => ({ status, finding, label, text, tag: '', id: '', ...extra });
const good = [
  check('ok', 'finding.sitesReal', 'Websites', 'lead to the real servers (36 addresses tested)'),
  check('ok', 'finding.trafficClean', 'Secure traffic', 'no sign of inspection'),
  check('ok', 'finding.routerOk', 'Router', 'no sign of a fake one'),
  check('info', 'finding.listeningMedium', 'Listening risk', 'medium, people with the password may capture traffic'),
];
const base = { version: '0.0.0', result: 'ok', reason: '', router: '02:00:00:00:00:01', checks: good, facts: [{ label: 'DNS servers', text: '192.0.2.1' }], advice: [], meanings: [], tip: '', suspects: [] };

const results = {
  ok: { ...base, tip: "Your Mac's firewall is off. Turn it on in System Settings > Network > Firewall." },
  caution: {
    ...base,
    result: 'caution',
    checks: [
      check('caution', 'finding.dnsChanged', 'DNS settings', 'changed since last time', { id: '02:00:00:00:00:01/finding.dnsChanged' }),
      check('caution', 'finding.trafficInspected', 'Secure traffic', 'inspected by Office Filter', { id: '02:00:00:00:00:01/finding.trafficInspected', tag: 'safe' }),
      ...good.slice(0, 1),
    ],
    advice: ["This Wi-Fi's settings changed since your last check. That's normal if you turned a VPN on or off, or someone updated the router. If nobody expected it, use a phone hotspot and tell IT."],
    meanings: ['If nobody you trust changed this, someone could have altered the router to send you to fake websites.'],
    suspects: ['198.51.100.7'],
  },
  danger: {
    ...base,
    result: 'danger',
    checks: [check('danger', 'finding.sitesFake', 'Websites', 'some lead to a fake server'), ...good.slice(1)],
    facts: [{ label: 'Fake server', text: 'www.example.com -> 203.0.113.9 (known)' }, ...base.facts],
    meanings: ['Some websites lead to the wrong server here. Whoever runs it could show you fake sign-in pages.', "This doesn't mean your accounts were stolen. The risk is higher if you typed a password here, especially after clicking past a security warning."],
    suspects: ['203.0.113.9'],
  },
  offline: { ...base, result: 'unknown', reason: 'offline', checks: [], facts: [] },
  login: { ...base, result: 'unknown', reason: 'login', checks: good.slice(3) },
};

const name = new URLSearchParams(location.search).get('state') ?? 'ok';
const state = {
  checking: name === 'checking',
  result: results[name] ?? (name.startsWith('update') ? results.ok : null),
  checkedAt: Date.now() - 120000,
  problem: name === 'failed' ? 'The check took too long.' : '',
  settings: { auto: true, updates: true },
  update: { supported: true, step: '', percent: 0, canInstall: name !== 'update-by-hand', ...(name.startsWith('update') && { version: '9.9.9', notes: 'Added\n\n• A made-up feature for this preview\n• Another one' }) },
  openAtLogin: false,
  canOpenWifiSettings: true,
};
let show = () => {};
export function onSampleState(handler) { show = () => handler(structuredClone(state)); }

export async function answer(command, values) {
  if (command === 'get_state') return structuredClone(state);
  if (command === 'set_auto') state.settings.auto = values.on;
  if (command === 'set_open_at_login') state.openAtLogin = values.on;
  if (command === 'set_updates') state.settings.updates = values.on;
  if (command === 'look_for_update') state.update.step = 'latest';
  if (command === 'put_off_update') state.update.version = null;
  if (command === 'install_update') Object.assign(state.update, { step: 'downloading', percent: 40 });
  if (command === 'mark') state.result.checks.find((item) => item.id === values.id).tag = values.tag;
  if (command === 'check_now') {
    state.checking = true;
    setTimeout(() => Object.assign(state, { checking: false, result: results[name] ?? results.ok, checkedAt: Date.now() }) && show(), 3000);
  }
  show();
  return null;
}
