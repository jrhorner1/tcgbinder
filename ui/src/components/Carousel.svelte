<!-- The carousel: cards one at a time, the middle one full size and the ones either
     side turned away and smaller. Scroll or swipe sideways (or the mouse wheel, or ←/→)
     to move; it settles on a card. Click the middle card (or Space) to turn it over;
     Open (or Enter) opens its page. With `remember`, it starts where it was left last
     time, else at the first card. -->
<script lang="ts">
  import { tick } from "svelte";
  import { store } from "../lib/app.svelte";
  import type { ViewCard } from "../lib/views";
  import FlipCard from "./FlipCard.svelte";

  let { cards, remember = "", onopen }: { cards: ViewCard[]; remember?: string; onopen: (key: string) => void } = $props();

  let strip = $state<HTMLDivElement>();
  const items: HTMLElement[] = [];
  let index = $state(0);
  let flipped = $state<string | null>(null);
  // Moved by you (not just placed): from then on, where it is is remembered.
  let touched = false;
  let frame = 0;
  let painted = new Set<number>();

  const width = () => items[0]?.offsetWidth || 1;
  const current = $derived(cards[index]);

  // Turns, shrinks and fades the cards near the middle by how far each is from it.
  // Runs once a frame while scrolling, setting styles directly (no re-render).
  function paint() {
    frame = 0;
    if (!strip || !cards.length) return;
    const w = width();
    const pos = strip.scrollLeft / w;
    const i = Math.max(0, Math.min(cards.length - 1, Math.round(pos)));
    if (i !== index) {
      index = i;
      flipped = null;
      if (touched && remember) store(`carousel:${remember}`, cards[i].key);
    }
    const near = new Set<number>();
    for (let k = Math.max(0, i - 4); k <= Math.min(cards.length - 1, i + 4); k++) {
      const el = items[k];
      if (!el) continue;
      near.add(k);
      const p = Math.max(-3, Math.min(3, k - pos));
      const a = Math.abs(p);
      el.style.transform = `perspective(1400px) translateX(${-p * w * 0.12}px) rotateY(${-p * 32}deg) scale(${1 - Math.min(a, 1) * 0.14})`;
      el.style.transformOrigin = p > 0 ? "left center" : "right center";
      el.style.opacity = String(1 - Math.min(a, 2) * 0.3);
      el.style.zIndex = String(100 - Math.round(a * 10));
    }
    for (const k of painted) if (!near.has(k) && items[k]) items[k].style.opacity = "0";
    painted = near;
  }
  const schedule = () => { if (!frame) frame = requestAnimationFrame(paint); };

  function jump(i: number, smooth = false) {
    if (!strip) return;
    strip.scrollTo({ left: i * width(), behavior: smooth ? "smooth" : "instant" });
    schedule();
  }

  // New cards (filters changed, or more of a set loaded): until you've moved it, stay on
  // the remembered card or the first; after, stay on the card you're on if it's still
  // there.
  $effect(() => {
    const keys = cards.map((c) => c.key);
    tick().then(() => {
      const on = touched ? keys.indexOf(current?.key ?? "") : -1;
      if (on >= 0) { jump(on); return; }
      touched = false;
      const saved = remember ? store(`carousel:${remember}`) : null;
      jump(Math.max(0, keys.indexOf(saved ?? "")));
    });
  });

  // A mouse wheel (up and down) turns the carousel; trackpads swipe it sideways anyway.
  // Any press or wheel counts as you moving it.
  $effect(() => {
    const el = strip;
    if (!el) return;
    const wheel = (e: WheelEvent) => {
      if (Math.abs(e.deltaY) <= Math.abs(e.deltaX)) return;
      e.preventDefault();
      touched = true;
      el.scrollLeft += e.deltaY;
    };
    const press = () => { touched = true; };
    el.addEventListener("wheel", wheel, { passive: false });
    el.addEventListener("pointerdown", press);
    return () => { el.removeEventListener("wheel", wheel); el.removeEventListener("pointerdown", press); };
  });

  // Space and Enter belong to a focused button elsewhere (the view switch); on the
  // carousel's own cards, Space turns the middle one over.
  const isButton = (t: HTMLElement) => t.tagName === "BUTTON" || t.tagName === "A";

  function key(e: KeyboardEvent) {
    const t = e.target as HTMLElement;
    if (["INPUT", "SELECT", "TEXTAREA"].includes(t.tagName) || t.isContentEditable || e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
      e.preventDefault();
      touched = true;
      jump(Math.max(0, Math.min(cards.length - 1, index + (e.key === "ArrowRight" ? 1 : -1))), true);
    } else if (e.key === " " && (!isButton(t) || strip?.contains(t))) {
      e.preventDefault();
      if (current) flipped = flipped === current.key ? null : current.key;
    } else if (e.key === "Enter" && !isButton(t) && current) {
      onopen(current.key);
    }
  }

  function clicked(k: number) {
    if (k === index) flipped = flipped === cards[k].key ? null : cards[k].key;
    else { touched = true; jump(k, true); }
  }
</script>

<svelte:window onkeydown={key} onresize={() => jump(index)} />

<div class="carousel">
  <div class="strip" bind:this={strip} onscroll={schedule}>
    {#each cards as c, k (c.key)}
      <button type="button" class="item" bind:this={items[k]} onclick={() => clicked(k)}
        aria-label={k === index ? `${c.name}: turn it over` : `${c.name}: bring it to the middle`}>
        <FlipCard uri={c.image_uri} name={c.name} flipped={flipped === c.key} />
      </button>
    {/each}
  </div>
  {#if current}
    <div class="caption">
      <strong>{current.name}</strong>
      <span class="muted">{current.set_name} · {current.set.toUpperCase()} {current.collector_number}</span>
      <span class="price">{current.detail}</span>
      <span class="where muted">{(index + 1).toLocaleString()} of {cards.length.toLocaleString()}</span>
      <button type="button" class="link" onclick={() => onopen(current.key)}>Open its page</button>
      <span class="hint muted">← → or scroll to move · click the middle card or Space to turn it over · Enter opens it</span>
    </div>
  {/if}
</div>

<style>
  .carousel { --w: clamp(200px, 24vw, 330px); display: flex; flex-direction: column; align-items: center; gap: 14px; padding: 8px 0 4px; }
  .strip {
    width: 100%; display: flex; overflow-x: auto; overflow-y: hidden; scroll-snap-type: x mandatory; overscroll-behavior-x: contain;
    padding: 18px calc(50% - var(--w) / 2) 26px; scrollbar-width: none;
  }
  .strip::-webkit-scrollbar { display: none; }
  .item {
    flex: 0 0 var(--w); width: var(--w); scroll-snap-align: center; padding: 0; display: block; border: 0; background: none; opacity: 0; position: relative;
    filter: drop-shadow(0 8px 14px rgb(0 0 0 / 40%)); will-change: transform;
  }
  .caption { display: grid; justify-items: center; gap: 3px; text-align: center; min-height: 9em; }
  .caption strong { font-size: 18px; }
  .price { font-variant-numeric: tabular-nums; }
  .where { font-size: 12px; }
  .hint { font-size: 12px; margin-top: 6px; }
</style>
