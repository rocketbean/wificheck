<script setup>
import { useI18n } from 'vue-i18n';
import Icon from './Icon.vue';

defineProps({ update: { type: Object, required: true } });
const emit = defineEmits(['run']);
const { t } = useI18n();
</script>

<template>
  <div class="group update" role="status">
    <section>
      <h2><Icon name="download" />{{ t('app.updateTitle', { version: update.version }) }}</h2>
      <template v-if="update.step === 'downloading'">
        <p>{{ t('app.updating', { percent: update.percent }) }}. {{ t('app.updateRestarts') }}</p>
        <progress :value="update.percent" max="100" :aria-label="t('app.updating', { percent: update.percent })"></progress>
      </template>
      <template v-else>
        <p v-if="update.step === 'failed'">{{ t('app.updateFailed') }}</p>
        <p v-else-if="!update.canInstall">{{ t('app.updateByHand') }}</p>
        <div class="actions">
          <button v-if="update.canInstall && update.step !== 'failed'" class="small strong" @click="emit('run', 'install_update')">{{ t('app.updateNow') }}</button>
          <button v-else class="small strong" @click="emit('run', 'open_link', { name: 'downloads' })">{{ t('app.updateGet') }}</button>
          <button class="small" @click="emit('run', 'put_off_update', { skip: false })">{{ t('app.updateLater') }}</button>
        </div>
      </template>
    </section>
    <details v-if="update.notes">
      <summary>{{ t('app.whatsNew') }}<Icon name="down" :size="16" /></summary>
      <p class="inside notes">{{ update.notes }}</p>
    </details>
    <button v-if="update.step !== 'downloading'" class="row link" @click="emit('run', 'put_off_update', { skip: true })">{{ t('app.updateSkip') }}</button>
  </div>
</template>
