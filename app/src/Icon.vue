<script setup>
defineProps({ name: { type: String, required: true }, size: { type: Number, default: 18 } });
</script>

<template>
  <svg :width="size" :height="size" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" :class="`icon-${name}`">
    <template v-if="name === 'check'"><circle cx="12" cy="12" r="11" fill="currentColor" stroke="none" /><path class="cut" d="m7 12.5 3.5 3.5L17 9" /></template>
    <template v-else-if="name === 'safe'"><path d="M12 1 3 4.3v7c0 5.5 3.8 9.7 9 11.7 5.2-2 9-6.2 9-11.7v-7z" fill="currentColor" stroke="none" /><path class="cut draw" pathLength="1" d="m7.8 12.2 3 3L16.3 9" stroke-width="2.4" /></template>
    <template v-else-if="name === 'warning'"><path d="M12 2.5 23 21.5H1z" fill="currentColor" stroke="none" /><path class="cut" d="M12 9.5v5M12 18v.1" /></template>
    <template v-else-if="name === 'stop'"><path d="M7.5 1h9L23 7.5v9L16.500 23h-9L1 16.500v-9z" fill="currentColor" stroke="none" /><path class="cut" d="m8.500 8.500 7 7m0-7-7 7" /></template>
    <template v-else-if="name === 'question'"><circle cx="12" cy="12" r="10" /><path d="M9.300 9.200a2.800 2.800 0 1 1 4 2.600c-.9.400-1.300 1-1.300 1.900M12 17v.1" /></template>
    <template v-else-if="name === 'info'"><circle cx="12" cy="12" r="10" /><path d="M12 11v6M12 7.500v.1" /></template>
    <path v-else-if="name === 'shield'" d="M12 2 4 5v6.500c0 5 3.400 8.700 8 10.500 4.600-1.800 8-5.500 8-10.500V5z" />
    <!-- The app's icon: a magnifying glass over Wi-Fi waves -->
    <template v-else-if="name === 'scan'"><circle cx="10.3" cy="10.3" r="8" /><path d="m16.3 16.3 5.2 5.2" stroke-width="2.6" /><path class="wave" d="M8.2 11.7a2.9 2.9 0 0 1 4.2 0" stroke-width="1.7" /><path class="wave" d="M6.2 9.3a5.7 5.7 0 0 1 8.2 0" stroke-width="1.7" /><circle cx="10.3" cy="14" r="1.2" fill="currentColor" stroke="none" /></template>
    <path v-else-if="name === 'tick'" class="draw" pathLength="1" d="m5 12.5 4.5 4.5L19 7.5" stroke-width="2.6" />
    <path v-else-if="name === 'out'" d="M7 17 17 7M9 7h8v8" />
    <path v-else-if="name === 'download'" d="M12 4v11m-5-5 5 5 5-5M5 20h14" />
    <path v-else-if="name === 'down'" d="m6 9 6 6 6-6" />
    <path v-else-if="name === 'back'" d="m14 6-6 6 6 6" />
    <template v-else-if="name === 'sliders'"><path d="M4 7h9M19 7h1M4 17h1M11 17h9" /><circle cx="16" cy="7" r="3" /><circle cx="8" cy="17" r="3" /></template>
    <template v-else-if="name === 'linkedin'"><rect x="1" y="1" width="22" height="22" rx="3" fill="currentColor" stroke="none" /><path class="cut" d="M6.8 10v7.5M6.8 5.4V8M11 17.5V10M11 13.2c0-4.2 6.4-4.2 6.4 0v4.3" stroke-width="2.6" stroke-linecap="butt" /></template>
    <path v-else-if="name === 'github'" fill="currentColor" stroke="none" d="M12 .297c-6.630 0-12 5.373-12 12 0 5.303 3.438 9.800 8.205 11.385.600.113.820-.258.820-.577 0-.285-.010-1.040-.015-2.040-3.338.724-4.042-1.610-4.042-1.610C4.422 18.070 3.633 17.700 3.633 17.700c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.070 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.760-1.605-2.665-.300-5.466-1.332-5.466-5.930 0-1.310.465-2.380 1.235-3.220-.135-.303-.540-1.523.105-3.176 0 0 1.005-.322 3.300 1.230.960-.267 1.980-.399 3-.405 1.020.006 2.040.138 3 .405 2.280-1.552 3.285-1.230 3.285-1.230.645 1.653.240 2.873.120 3.176.765.840 1.230 1.910 1.230 3.220 0 4.610-2.805 5.625-5.475 5.920.420.360.810 1.096.810 2.220 0 1.606-.015 2.896-.015 3.286 0 .315.210.690.825.570C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12" />
  </svg>
</template>
