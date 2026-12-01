<!-- A card full screen, to look closer: pinch, ⌘/Ctrl-scroll or scroll to zoom (up to
     4×, from where the pointer is), drag or scroll to move around while zoomed,
     double-click to zoom in or back out. Turn over flips it; Esc, ✕ or a click
     outside the card closes it. Moves are drawn straight to the picture's transform,
     so they keep up with the pointer. -->
<script lang="ts">
  import { onMount } from "svelte";
  import FlipCard from "../components/FlipCard.svelte";

  let { uri, name, flipped = $bindable(false), onclose }: { uri: string; name: string; flipped?: boolean; onclose: () => void } = $props();

  const MAX = 4;
  let scale = $state(1), x = $state(0), y = $state(0);
  // Animate a jump (double-click, a button), not a drag or a scroll.
  let easing = $state(false);
  let screen = $state({ w: innerWidth, h: innerHeight });
  // The card fitted to the screen, before zooming.
  const card = $derived.by(() => { const h = Math.min(screen.h - 64, ((screen.w - 64) * 680) / 488); return { w: (h * 488) / 680, h }; });

  function clamp() {
    const mx = Math.max(0, (card.w * scale - screen.w) / 2), my = Math.max(0, (card.h * scale - screen.h) / 2);
    x = Math.min(mx, Math.max(-mx, x));
    y = Math.min(my, Math.max(-my, y));
  }

  /** Zooms by `factor`, keeping the point under (cx, cy) where it is. */
  function zoomAt(factor: number, cx = screen.w / 2, cy = screen.h / 2) {
    const next = Math.min(MAX, Math.max(1, scale * factor));
    const px = cx - screen.w / 2, py = cy - screen.h / 2;
    x = px - ((px - x) * next) / scale;
    y = py - ((py - y) * next) / scale;
    scale = next;
    if (scale === 1) { x = 0; y = 0; }
    clamp();
  }

  function jump(to: number, cx?: number, cy?: number) {
    easing = true;
    zoomAt(to / scale, cx, cy);
    setTimeout(() => { easing = false; }, 260);
  }

  let stage = $state<HTMLDivElement>();
  let drag: { x: number; y: number; moved: number } | null = null;
  let dragged = false;

  onMount(() => {
    const el = stage!;
    // A pinch on a trackpad arrives as a wheel with Ctrl held: zoom. Zoomed in, a plain
    // scroll moves around; at normal size it zooms (a mouse wheel's way in).
    const wheel = (e: WheelEvent) => {
      e.preventDefault();
      easing = false;
      if (e.ctrlKey || e.metaKey || scale === 1) zoomAt(Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.0025)), e.clientX, e.clientY);
      else { x -= e.deltaX; y -= e.deltaY; clamp(); }
    };
    el.addEventListener("wheel", wheel, { passive: false });
    const resize = () => { screen = { w: innerWidth, h: innerHeight }; clamp(); };
    addEventListener("resize", resize);
    return () => { el.removeEventListener("wheel", wheel); removeEventListener("resize", resize); };
  });

  function down(e: PointerEvent) {
    if (e.button !== 0) return;
    drag = { x: e.clientX, y: e.clientY, moved: 0 };
    dragged = false;
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
  }
  function move(e: PointerEvent) {
    if (!drag) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    drag.x = e.clientX; drag.y = e.clientY; drag.moved += Math.abs(dx) + Math.abs(dy);
    if (drag.moved > 4) dragged = true;
    if (scale > 1) { easing = false; x += dx; y += dy; clamp(); }
  }
  function up() { drag = null; }

  // A click (not the end of a drag) on the card turns it over; outside it, at normal
  // size, closes.
  function click(e: MouseEvent) {
    if (dragged) return;
    const onCard = (e.target as HTMLElement).closest(".zoom");
    if (onCard) flipped = !flipped;
    else if (scale === 1) onclose();
  }

  function key(e: KeyboardEvent) {
    if (e.key === "Escape") { e.preventDefault(); onclose(); }
    else if (e.key === "+" || e.key === "=") jump(Math.min(MAX, scale * 1.5));
    else if (e.key === "-") jump(Math.max(1, scale / 1.5));
    else if (e.key === "0") jump(1);
    else if (e.key === " ") { e.preventDefault(); flipped = !flipped; }
  }
</script>

<svelte:window onkeydown={key} />

<div class="viewer" role="dialog" aria-modal="true" aria-label="{name}, full screen">
  <div class="stage" bind:this={stage} class:zoomed={scale > 1} role="presentation"
    onpointerdown={down} onpointermove={move} onpointerup={up} onpointercancel={up} onclick={click}
    ondblclick={(e) => jump(scale > 1 ? 1 : 2.5, e.clientX, e.clientY)}>
    <div class="zoom" class:easing style:width="{card.w}px" style:height="{card.h}px" style:transform="translate({x}px, {y}px) scale({scale})">
      <FlipCard {uri} {name} {flipped} />
    </div>
  </div>
  <div class="tools">
    <button type="button" onclick={() => (flipped = !flipped)}>Turn over</button>
    <button type="button" aria-label="Zoom out" disabled={scale <= 1} onclick={() => jump(Math.max(1, scale / 1.5))}>−</button>
    <span class="pct">{Math.round(scale * 100)}%</span>
    <button type="button" aria-label="Zoom in" disabled={scale >= MAX} onclick={() => jump(Math.min(MAX, scale * 1.5))}>+</button>
    <button type="button" class="close" aria-label="Close" onclick={onclose}>✕</button>
  </div>
</div>

<style>
  .viewer { position: fixed; inset: 0; z-index: 1000; background: rgb(0 0 0 / 92%); }
  .stage { position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; overflow: hidden; touch-action: none; cursor: zoom-in; }
  .stage.zoomed { cursor: grab; }
  .stage.zoomed:active { cursor: grabbing; }
  .zoom { transform-origin: center; will-change: transform; }
  .zoom.easing { transition: transform .25s ease-out; }
  .tools { position: absolute; top: 14px; right: 14px; display: flex; gap: 6px; align-items: center; background: rgb(30 30 34 / 85%); padding: 6px; border-radius: 12px; }
  .tools button { background: rgb(255 255 255 / 10%); border-color: transparent; color: #fff; min-width: 34px; }
  .pct { color: #ccc; font-size: 13px; min-width: 3.5em; text-align: center; font-variant-numeric: tabular-nums; }
</style>
