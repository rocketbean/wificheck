// Turns locales/*.json into Bash and PowerShell code. Both come out as plain ASCII,
// because Windows PowerShell 5.1 misreads other characters in a script.
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

const MARKER = /^# @MESSAGES@.*$/m;
// Control characters could change the terminal, | separates columns in the Bash part,
// and the last two ranges can make text appear in a different order than it's written
const NOT_ALLOWED = /[\p{Cc}|\u202a-\u202e\u2066-\u2069]/u;

function flatten(value, file, path = []) {
  if (typeof value === 'string') return { [path.join('.')]: value };
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    throw new Error(`${file}: ${path.join('.') || 'the file'} must be text or a group of messages`);
  }
  return Object.assign({}, ...Object.entries(value).map(([key, item]) => {
    if (!/^[A-Za-z][A-Za-z0-9]*$/.test(key)) throw new Error(`${file}: "${key}" can only have letters and numbers`);
    return flatten(item, file, [...path, key]);
  }));
}

const placeholders = (text) => [...new Set(text.match(/\{\w+\}/g))].sort().join(' ');

export function loadMessages(folder) {
  const languages = {};
  for (const file of readdirSync(folder).filter((name) => name.endsWith('.json')).sort()) {
    const language = file.slice(0, -'.json'.length).toLowerCase();
    if (!/^[a-z]{2,3}(-[a-z0-9]+)*$/.test(language)) throw new Error(`locales/${file}: name it after a language code, such as fr.json or pt-BR.json`);
    let data;
    try { data = JSON.parse(readFileSync(join(folder, file), 'utf8')); } catch (error) { throw new Error(`locales/${file}: ${error.message}`); }
    languages[language] = flatten(data, `locales/${file}`);
  }

  const english = languages.en;
  if (!english) throw new Error('locales/en.json is missing');
  for (const [language, messages] of Object.entries(languages)) {
    for (const [key, text] of Object.entries(messages)) {
      const where = `locales/${language}.json: ${key}`;
      if (!Object.hasOwn(english, key)) throw new Error(`${where} isn't in en.json`);
      if (!text.trim()) throw new Error(`${where} is empty`);
      if (NOT_ALLOWED.test(text)) throw new Error(`${where} has a line break, a | or a hidden character`);
      if (placeholders(text) !== placeholders(english[key])) {
        throw new Error(`${where} must use these placeholders: ${placeholders(english[key]) || 'none'}`);
      }
    }
    const missing = Object.keys(english).length - Object.keys(messages).length;
    if (missing) console.log(`locales/${language}.json: ${missing} messages aren't translated yet, so they stay in English`);
  }
  return languages;
}

// Finds typing mistakes in the keys that the source files use
export function checkKeys(english, sources) {
  const groups = [...new Set(Object.keys(english).map((key) => key.split('.')[0]))].join('|');
  const used = new Set();
  for (const [file, text] of Object.entries(sources)) {
    // In JavaScript, result.value could be a variable, so only text in quotes counts as a key
    const before = /\.(vue|js)$/.test(file) ? "(?<=')" : '(?<![\\w$./-])';
    for (const [key] of text.matchAll(new RegExp(`${before}(?:${groups})\\.[a-z]\\w*`, 'g'))) {
      if (!Object.hasOwn(english, key)) throw new Error(`${file} uses ${key}, which isn't in locales/en.json`);
      used.add(key);
    }
  }
  const unused = Object.keys(english).filter((key) => !used.has(key));
  if (unused.length) throw new Error(`locales/en.json has messages that nothing uses: ${unused.join(', ')}`);
}

// The app reads its own messages from the JSON files
const forScripts = (messages) => Object.entries(messages).filter(([key]) => !key.startsWith('app.'));

function bashText(text) {
  const escaped = text.replace(/[\\']/g, '\\$&');
  return `$'${escaped.replace(/[^\x20-\x7e]+/g, (part) =>
    [...Buffer.from(part)].map((byte) => `\\${byte.toString(8)}`).join(''))}'`;
}

function powershellText(text) {
  const parts = text.match(/[\x20-\x7e]+|[^\x20-\x7e]/g).map((part) =>
    /^[\x20-\x7e]/.test(part) ? `'${part.replaceAll("'", "''")}'` : `[char]${part.charCodeAt(0)}`);
  return parts[0].startsWith("'") ? parts.join(' + ') : ["''", ...parts].join(' + ');
}

export function insertBash(source, languages) {
  const cases = Object.entries(languages).map(([language, messages]) => [
    `    ${language})`,
    ...forScripts(messages).map(([key, text]) => `      M_${key.replace('.', '_')}=${bashText(text)}`),
    '      ;;',
  ].join('\n'));
  return insert(source, `load_messages() {\n  case "$1" in\n${cases.join('\n')}\n    *) return 1 ;;\n  esac\n}`);
}

export function insertPowershell(source, languages) {
  const tables = Object.entries(languages).map(([language, messages]) => [
    `    '${language}' = @{`,
    ...forScripts(messages).map(([key, text]) => `        '${key}' = ${powershellText(text)}`),
    '    }',
  ].join('\n'));
  return insert(source, `$AllMessages = @{\n${tables.join('\n')}\n}`);
}

function insert(source, code) {
  if (!MARKER.test(source)) throw new Error('a source file has lost its # @MESSAGES@ line');
  return source.replace(MARKER, () => code);
}
