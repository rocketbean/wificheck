<script setup>
import { computed, nextTick, onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { onState, send } from './backend.js';
import Icon from './Icon.vue';
import NeonLogo from './NeonLogo.vue';
import Settings from './Settings.vue';
import Switch from './Switch.vue';
import UpdateNotice from './UpdateNotice.vue';
import { language } from './i18n.js';

const { t } = useI18n();
const state = ref({ checking: false, result: null, checkedAt: 0, problem: '', settings: { auto: false }, openAtLogin: false, update: {} });
const showSettings = ref(false);
const settingsButton = ref(null);
const opened = ref(0);
const error = ref('');
const copied = ref(false);
const now = ref(Date.now());

const result = computed(() => state.value.result);
const cautions = computed(() => result.value?.checks.filter((check) => check.status === 'caution') ?? []);

// What the top of the panel says: color, icon, title and note
const view = computed(() => {
  if (state.value.checking) return { color: 'plain', icon: 'scan', title: t('app.checking'), note: t('app.checkingTime') };
  if (state.value.problem) return { color: 'plain', icon: 'question', title: t('app.failed'), note: t('app.failedNote') };
  if (!result.value) return { color: 'plain', icon: 'shield', title: t('app.new'), note: t('app.newNote') };
  switch (result.value.result) {
    case 'ok': return { color: 'ok', icon: 'safe', title: t('app.ok'), note: t('app.okNote') };
    case 'partly': return { color: 'caution', icon: 'warning', title: t('app.partly'), note: t('app.partlyNote') };
    case 'danger': return { color: 'danger', icon: 'stop', title: t('app.danger'), note: t('app.dangerNote') };
    case 'caution': {
      const allMarked = cautions.value.every((check) => check.tag);
      return { color: 'caution', icon: 'warning', title: t('app.caution'), note: t(allMarked ? 'app.allMarkedNote' : 'app.cautionNote') };
    }
  }
  switch (result.value.reason) {
    case 'login': return { color: 'plain', icon: 'question', title: t('app.login'), note: t('app.loginNote') };
    case 'offline': return { color: 'plain', icon: 'question', title: t('app.offline'), note: t('app.offlineNote') };
    case 'tools': return { color: 'plain', icon: 'question', title: t('app.failed'), note: t('app.toolsNote') };
    default: return { color: 'plain', icon: 'question', title: t('app.failed'), note: t('app.failedNote') };
  }
});

const steps = computed(() => {
  if (result.value?.result === 'danger') {
    return ['result.dangerDisconnect', 'result.dangerNoSignIn', 'result.dangerTellIt', 'result.dangerClickedPast'].map((key) => t(key));
  }
  if (result.value?.reason === 'login') return [`${t('result.loginPage')} ${t('result.loginPassword')}`, t('result.loginRunAgain')];
  if (result.value?.reason === 'offline') return [t('result.offlineConnect'), t('result.offlineHotspot')];
  return [];
});

// Items to act on come first, and marked ones have their own buttons above
const otherChecks = computed(() => {
  const order = ['danger', 'ok', 'info'];
  return (result.value?.checks ?? []).filter((check) => check.status !== 'caution')
    .sort((a, b) => order.indexOf(a.status) - order.indexOf(b.status));
});

// The main tests, listed before there's a result to show
const tests = ['label.websites', 'label.secureTraffic', 'label.securePages', 'label.router', 'label.dnsSettings', 'label.wifi'];

const checkedText = computed(() => {
  const minutes = Math.floor((now.value - state.value.checkedAt) / 60000);
  if (minutes < 1) return t('app.checkedNow');
  if (minutes < 60) return t('app.checkedMinutes', { count: minutes });
  return t('app.checkedAt', { time: new Date(state.value.checkedAt).toLocaleString(language, { weekday: 'short', hour: 'numeric', minute: '2-digit' }) });
});

async function run(command, values) {
  error.value = '';
  try { await send(command, values); } catch (problem) { error.value = String(problem); }
}

async function copyDetails() {
  const { checks, facts } = result.value;
  const lines = [
    `WifiCheck ${result.value.version}: ${view.value.title}`,
    checkedText.value,
    '',
    ...checks.map((check) => `[${check.status}] ${check.label}: ${check.text}`),
    '',
    ...facts.map((fact) => `${fact.label}: ${fact.text}`),
  ];
  try {
    await navigator.clipboard.writeText(lines.join('\n'));
    copied.value = true;
    setTimeout(() => { copied.value = false; }, 2000);
  } catch (problem) { error.value = String(problem); }
}

async function closeSettings() {
  showSettings.value = false;
  await nextTick();
  settingsButton.value.focus();
}

// The panel gets the focus each time it opens, and the logo draws itself again
function countOpening() { opened.value++; }

let clock;
onMounted(async () => {
  onState((next) => { state.value = next; now.value = Date.now(); });
  window.addEventListener('focus', countOpening);
  clock = setInterval(() => { now.value = Date.now(); }, 30000);
  await run('ready', {
    texts: {
      language,
      open: t('app.openPanel'),
      check: t('app.checkNow'),
      quit: t('app.quit'),
      danger_title: t('app.danger'),
      danger_body: t('app.dangerNotice'),
      caution_title: `${t('app.caution')}: ${t('app.cautionNote')}`,
      // Rust fills in the version
      update_title: t('app.updateTitle', { version: '{version}' }),
    },
  });
  state.value = await send('get_state');
});
onUnmounted(() => {
  clearInterval(clock);
  window.removeEventListener('focus', countOpening);
});
</script>

<template>
  <main class="panel" :class="[view.color, { checking: state.checking, behind: showSettings }]" :inert="showSettings">
    <div class="sky" aria-hidden="true"><NeonLogo :key="`${opened} ${view.color}`" /></div>
    <header>
      <div class="bar">
        <span>WifiCheck</span>
        <button ref="settingsButton" class="icon-button" :aria-label="t('app.settings')" :title="t('app.settings')" @click="showSettings = true"><Icon name="sliders" /></button>
      </div>
      <div class="answer" role="status">
        <div class="mark">
          <i v-for="ring in 3" :key="ring" class="ring" aria-hidden="true"></i>
          <i class="glow-ring" aria-hidden="true"></i>
          <Icon :key="view.icon" :name="view.icon" :size="36" />
        </div>
        <div :key="view.title" class="words">
          <h1>{{ view.title }}</h1>
          <p>{{ view.note }}</p>
        </div>
      </div>
    </header>

    <div :key="state.checking ? 'checking' : state.checkedAt" class="body">
      <p v-if="error" class="error" role="alert">{{ error }}</p>
      <!-- A dangerous network comes first, and isn't the place to download anything -->
      <UpdateNotice v-if="state.update.version && !state.checking && result?.result !== 'danger'" :update="state.update" @run="run" />
      <div v-if="!state.checking && state.problem" class="group">
        <p>{{ state.problem }}</p>
        <section><h2>{{ t('result.whatToDo') }}</h2><p>{{ t('result.notCheckedAdvice') }}</p></section>
      </div>
      <div v-else-if="state.checking || !result" class="group">
        <p>{{ t(state.checking ? 'app.wait' : 'app.newHelp') }}</p>
        <ul class="tests">
          <li v-for="(label, index) in tests" :key="label" :style="{ '--row': index }"><i aria-hidden="true"></i>{{ t(label) }}</li>
        </ul>
      </div>

      <template v-else>
        <div v-if="cautions.length" class="group">
          <section v-for="check in cautions" :key="check.finding">
            <h2>{{ check.label }}: {{ check.text }}</h2>
            <div v-if="check.tag" key="marked" class="actions">
              <span class="tag"><Icon name="tick" :size="14" />{{ t(check.tag === 'safe' ? 'mark.safe' : 'mark.ignored') }}</span>
              <button class="link" @click="run('mark', { id: check.id, tag: '' })">{{ t('app.undo') }}</button>
            </div>
            <div v-else-if="check.id && result.result === 'caution'" key="unmarked" class="actions">
              <button class="small" @click="run('mark', { id: check.id, tag: 'safe' })">{{ t('app.markSafe') }}</button>
              <button class="small" @click="run('mark', { id: check.id, tag: 'ignored' })">{{ t('app.ignore') }}</button>
            </div>
          </section>
          <p v-if="result.result === 'caution'" class="quiet">{{ t('app.staysSilent') }}</p>
        </div>

        <div v-if="steps.length || result.advice.length || result.meanings.length" class="group">
          <section v-if="steps.length">
            <h2>{{ t('result.whatToDo') }}</h2>
            <ol><li v-for="step in steps" :key="step">{{ step }}</li></ol>
          </section>
          <section v-else-if="result.advice.length">
            <h2>{{ t('result.whatToDo') }}</h2>
            <p v-for="text in result.advice" :key="text">{{ text }}</p>
          </section>
          <section v-if="result.meanings.length">
            <h2>{{ t('meaning.title') }}</h2>
            <p v-for="text in result.meanings" :key="text">{{ text }}</p>
          </section>
        </div>

        <ul v-if="otherChecks.length" class="group checks">
          <li v-for="(check, index) in otherChecks" :key="check.finding" :style="{ '--row': Math.min(index, 7) }">
            <Icon :name="{ ok: 'check', danger: 'stop' }[check.status] ?? 'info'" :size="20" :class="check.status" />
            <span><b>{{ check.label }}</b> {{ check.text }}</span>
          </li>
        </ul>

        <div class="group">
          <section v-if="result.tip"><h2>{{ t('result.tip') }}</h2><p>{{ result.tip }}</p></section>
          <details>
            <summary>{{ t('result.details') }}<Icon name="down" :size="16" /></summary>
            <div class="inside">
              <dl><template v-for="(fact, index) in result.facts" :key="index"><dt>{{ fact.label }}</dt><dd>{{ fact.text }}</dd></template></dl>
              <button class="link" @click="copyDetails"><Icon v-if="copied" name="tick" :size="14" />{{ t(copied ? 'app.copied' : 'app.copyDetails') }}</button>
              <template v-if="result.suspects.length">
                <p class="quiet">{{ t('lookup.help') }}</p>
                <button v-for="address in result.suspects" :key="address" class="link" @click="run('look_up', { address })">{{ t('app.whoOwns', { address }) }}</button>
              </template>
            </div>
          </details>
          <p class="quiet">{{ checkedText }}. {{ t('app.neverClickPast') }}</p>
        </div>
      </template>
    </div>

    <footer>
      <button v-if="result?.result === 'danger' && !state.checking && state.canOpenWifiSettings" class="main" @click="run('open_wifi_settings')">{{ t('app.wifiSettings') }}</button>
      <button :class="result?.result === 'danger' ? 'second' : 'main'" :disabled="state.checking" @click="run('check_now')">
        {{ t(state.checking ? 'app.checking' : state.result ? 'app.checkAgain' : 'app.checkNow') }}
      </button>
      <Switch :label="t('app.auto')" :on="state.settings.auto" @change="(on) => run('set_auto', { on })" />
    </footer>
  </main>
  <Transition name="slide" :duration="280">
    <Settings v-if="showSettings" :class="view.color" :state="state" :error="error" @back="closeSettings" @run="run" />
  </Transition>
</template>
