<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from './Icon.vue';
import Switch from './Switch.vue';

defineProps({ state: { type: Object, required: true }, error: { type: String, default: '' } });
const emit = defineEmits(['back', 'run']);
const { t } = useI18n();
const version = __VERSION__;
const backButton = ref(null);
onMounted(() => backButton.value.focus());
</script>

<template>
  <main class="panel settings" @keydown.esc="emit('back')">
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
      </div>
      <section class="about">
        <h2>{{ t('app.about') }}</h2>
        <p>WifiCheck {{ version }}<br>{{ t('about.tagline') }}</p>
        <dl><dt>{{ t('about.author') }}</dt><dd>Nikko Mesina</dd></dl>
        <div class="links">
          <button class="icon-button" aria-label="GitHub" title="GitHub" @click="emit('run', 'open_link', { name: 'github' })"><Icon name="github" :size="22" /></button>
          <button class="link" @click="emit('run', 'open_link', { name: 'source' })">{{ t('about.source') }}</button>
        </div>
      </section>
    </div>
    <footer><button class="second" @click="emit('run', 'quit')">{{ t('app.quit') }}</button></footer>
  </main>
</template>
