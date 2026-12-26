<script setup>
import { useId } from 'vue';

// The app's icon as neon lines. The glass turns around the waves, so it has its own svg
const parts = {
  glass: ['M15.96 15.96A8 8 0 1 1 15.97 15.95', 'm16.3 16.3 5.2 5.2'],
  waves: ['M10.3 14v.01', 'M8.2 11.7a2.9 2.9 0 0 1 4.2 0', 'M6.2 9.3a5.7 5.7 0 0 1 8.2 0'],
};
const id = useId();
</script>

<template>
  <div class="neon" aria-hidden="true">
    <svg v-for="(lines, part) in parts" :key="part" :class="part" viewBox="0 0 24 24" fill="none" stroke-linecap="round">
      <defs>
        <linearGradient :id="`${id}-${part}`" gradientUnits="userSpaceOnUse" x1="2" y1="4" x2="20" y2="20">
          <stop offset="0" stop-color="var(--tone)" /><stop offset="1" stop-color="var(--tone-2)" />
        </linearGradient>
        <filter :id="`${id}-${part}-blur`" filterUnits="userSpaceOnUse" x="-4" y="-4" width="32" height="32"><feGaussianBlur stdDeviation=".5" /></filter>
      </defs>
      <g v-for="layer in ['glow', 'core']" :key="layer" :class="layer" :stroke="`url(#${id}-${part})`" :filter="layer === 'glow' ? `url(#${id}-${part}-blur)` : null">
        <path v-for="line in lines" :key="line" class="line" pathLength="1" :d="line" />
      </g>
    </svg>
  </div>
</template>
