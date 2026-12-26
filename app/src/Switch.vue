<script setup>
defineProps({ label: { type: String, required: true }, on: { type: Boolean, required: true } });
defineEmits(['change']);
</script>

<template>
  <button class="switch" role="switch" :aria-checked="on" @click="$emit('change', !on)">
    <span>{{ label }}</span><i aria-hidden="true"></i>
  </button>
</template>
