import { createI18n } from 'vue-i18n';

const messages = {};
for (const [path, module] of Object.entries(import.meta.glob('../../locales/*.json', { eager: true }))) {
  messages[path.split('/').pop().replace('.json', '').toLowerCase()] = module.default;
}

// The same rule as the terminal version: pt-BR, then pt, then English for anything missing
const wanted = navigator.language.toLowerCase();
export const language = [wanted, wanted.split('-')[0]].find((name) => messages[name]) ?? 'en';

export const i18n = createI18n({
  legacy: false,
  locale: language,
  fallbackLocale: [language.split('-')[0], 'en'],
  messages,
  missingWarn: false,
  fallbackWarn: false,
});
document.documentElement.lang = language;
