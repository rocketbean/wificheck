<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from './Icon.vue';
import NeonLogo from './NeonLogo.vue';
import Switch from './Switch.vue';
import UpdateNotice from './UpdateNotice.vue';

const props = defineProps({ state: { type: Object, required: true }, error: { type: String, default: '' } });
const emit = defineEmits(['back', 'run']);
const { t } = useI18n();
const version = __VERSION__;
const lookText = computed(() => {
  const { step, version: found } = props.state.update;
  if (step === 'looking') return t('app.updatesLooking');
  if (step === 'latest') return t('app.updatesLatest');
  return step === 'failed' && !found ? t('app.updatesFailed') : '';
});
const backButton = ref(null);
onMounted(() => backButton.value.focus());
</script>

<template>
  <main class="panel settings" @keydown.esc="emit('back')">
    <div class="sky" aria-hidden="true"><NeonLogo /></div>
    <header>
      <div class="bar">
        <button ref="backButton" class="icon-button" :aria-label="t('app.back')" :title="t('app.back')" @click="emit('back')"><Icon name="back" /></button>
        <h1>{{ t('app.settings') }}</h1>
      </div>
    </header>
    <div class="body">
      <p v-if="error" class="error" role="alert">{{ error }}</p>
      <div class="group">
        <section>
          <Switch :label="t('app.auto')" :on="state.settings.auto" @change="(on) => emit('run', 'set_auto', { on })" />
          <p class="quiet">{{ t('app.autoHelp') }}</p>
        </section>
        <section>
          <Switch :label="t('app.openAtLogin')" :on="state.openAtLogin" @change="(on) => emit('run', 'set_open_at_login', { on })" />
        </section>
        <section v-if="state.update.supported">
          <Switch :label="t('app.updates')" :on="state.settings.updates" @change="(on) => emit('run', 'set_updates', { on })" />
          <p class="quiet">{{ t('app.updatesHelp') }}</p>
          <p v-if="lookText" class="quiet" role="status">{{ lookText }}</p>
          <button v-else-if="!state.update.version" class="link" @click="emit('run', 'look_for_update')">{{ t('app.updatesLook') }}</button>
        </section>
      </div>
      <UpdateNotice v-if="state.update.version" :update="state.update" @run="(...args) => emit('run', ...args)" />
      <h2>{{ t('app.about') }}</h2>
      <div class="group about">
        <div class="row">
          <span class="logo"><Icon name="scan" :size="28" /></span>
          <div><h3>WifiCheck {{ version }}</h3><p class="quiet">{{ t('about.tagline') }}</p></div>
        </div>
        <div class="row">
          <dl><dt>{{ t('about.author') }}</dt><dd>Nikko Mesina</dd></dl>
          <button class="icon-button" aria-label="GitHub" title="GitHub" @click="emit('run', 'open_link', { name: 'github' })"><Icon name="github" :size="24" /></button>
          <button class="icon-button" aria-label="LinkedIn" title="LinkedIn" @click="emit('run', 'open_link', { name: 'linkedin' })"><Icon name="linkedin" :size="24" /></button>
        </div>
        <button class="row link" @click="emit('run', 'open_link', { name: 'source' })">{{ t('about.source') }}<Icon name="out" :size="16" /></button>
      </div>
    </div>
    <footer><button class="second" @click="emit('run', 'quit')">{{ t('app.quit') }}</button></footer>
  </main>
</template>
