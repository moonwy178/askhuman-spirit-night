<script setup lang="ts">
import { nextTick, onBeforeUnmount, onMounted, ref } from "vue";
import { arrivalAnimator, type ArrivalEnd, type ArrivalFrame, type ArrivalGeometry } from "./inboxArrival";
import arrivalAvatar from "./arrival-avatar.png";

const props = defineProps<{ measure: (id: string) => ArrivalGeometry | null }>();
const emit = defineEmits<{ settled: [id: string, reason: ArrivalEnd] }>();
const notices = ref<{ id: string; key: number }[]>([]);
const elements = new Map<string, HTMLElement>();
let sequence = 0;
let reduced: MediaQueryList | undefined;
let disposed = false;
function settle(id: string, reason: ArrivalEnd) {
  if (!notices.value.some(item => item.id === id)) return;
  notices.value = notices.value.filter(item => item.id !== id);
  elements.delete(id);
  emit("settled", id, reason);
}
function paint(id: string, state: ArrivalFrame) {
  const element = elements.get(id);
  if (!element) return;
  element.style.transform = `translate3d(${state.x - 44}px, ${state.y - 44}px, 0) scale(${state.scale}) rotate(${state.angle}deg)`;
  element.style.opacity = String(state.opacity);
  element.style.setProperty("--arrival-stretch-x", String(state.stretchX));
  element.style.setProperty("--arrival-stretch-y", String(state.stretchY));
  element.style.setProperty("--arrival-morph", String(state.morph));
  element.style.setProperty("--arrival-hole", String(1 - state.morph));
  element.style.setProperty("--arrival-plate", String(state.plateOpacity));
  element.style.setProperty("--arrival-halo", String(state.haloOpacity));
}
const animator = arrivalAnimator({ measure: id => props.measure(id), paint, settle });
async function play(id: string) {
  if (disposed || notices.value.some(item => item.id === id)) return;
  notices.value.push({ id, key: ++sequence });
  if (reduced?.matches || document.hidden) { settle(id, "unavailable"); return; }
  await nextTick();
  if (!disposed && elements.has(id)) animator.play(id);
}
function cancel(id: string) { animator.cancel(id); settle(id, "cancelled"); }
function clear() { animator.clear(); for (const item of [...notices.value]) settle(item.id, "cancelled"); }
function accessibilityChanged() { if (document.hidden || reduced?.matches) clear(); }
defineExpose({ play, cancel, clear });
onMounted(() => {
  reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)");
  if (reduced?.addEventListener) reduced.addEventListener("change", accessibilityChanged);
  else reduced?.addListener(accessibilityChanged);
  document.addEventListener("visibilitychange", accessibilityChanged);
});
onBeforeUnmount(() => {
  disposed = true; clear();
  document.removeEventListener("visibilitychange", accessibilityChanged);
  if (reduced?.removeEventListener) reduced.removeEventListener("change", accessibilityChanged);
  else reduced?.removeListener(accessibilityChanged);
});
</script>

<template>
  <div class="inbox-arrival-layer" aria-hidden="true">
    <div v-for="item in notices" :key="item.key" :ref="element => { if (element) elements.set(item.id, element as HTMLElement); }" class="inbox-arrival-floater" :data-arrival-id="item.id">
      <div class="inbox-arrival-halo" />
      <div class="inbox-arrival-face">
        <div class="inbox-arrival-dot" />
        <img :src="arrivalAvatar" alt="" class="inbox-arrival-avatar" draggable="false" />
      </div>
    </div>
  </div>
</template>

<style scoped>
.inbox-arrival-layer { position: absolute; inset: 0; z-index: 80; pointer-events: none; }
.inbox-arrival-layer * { pointer-events: none; }
.inbox-arrival-floater { position: absolute; left: 0; top: 0; width: 88px; height: 88px; opacity: 0; transform-origin: center; will-change: transform, opacity; }
.inbox-arrival-halo { position: absolute; inset: -36px; border-radius: 50%; background: radial-gradient(circle, rgba(38,133,232,.18), transparent 68%); opacity: var(--arrival-halo, 1); }
.inbox-arrival-face { position: absolute; inset: 0; display: grid; place-items: center; transform-origin: 50% 100%; transform: scale(var(--arrival-stretch-x, 1), var(--arrival-stretch-y, 1)); }
.inbox-arrival-avatar { position: absolute; width: 88px; height: 88px; object-fit: contain; border-radius: 12px; opacity: var(--arrival-hole, 1); }
.inbox-arrival-dot { width: calc(88px * 20 / 24); height: calc(88px * 20 / 24); border-radius: 50%; background: #2685e8; opacity: var(--arrival-morph, 0); }
</style>
