<!-- Cards as a grid of pictures: each opens its page. -->
<script lang="ts">
  import type { ViewCard } from "../lib/views";

  let { cards, onopen }: { cards: ViewCard[]; onopen: (key: string) => void } = $props();
</script>

<div class="grid">
  {#each cards as c (c.key)}
    <button type="button" class="tile" class:dim={c.dim} onclick={() => onopen(c.key)} title="{c.name} · {c.set_name} {c.collector_number}">
      <span class="pic">
        {#if c.image_uri}<img src={c.image_uri} alt={c.name} loading="lazy" decoding="async" />{:else}<span class="noimg">{c.name}</span>{/if}
        {#if c.badge}<span class="badge">{c.badge}</span>{/if}
      </span>
      <span class="cap">{c.detail}</span>
    </button>
  {/each}
</div>

<style>
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 16px 14px; }
  .tile { display: flex; flex-direction: column; justify-content: flex-start; align-items: stretch; gap: 5px; padding: 0; border: 0; background: none; text-align: center; color: var(--text); content-visibility: auto; contain-intrinsic-size: auto 240px; }
  .pic { position: relative; display: block; width: 100%; aspect-ratio: 488 / 680; border-radius: 4.5%; overflow: hidden; background: var(--panel-2); box-shadow: 0 2px 8px rgb(0 0 0 / 30%); transition: transform .15s; }
  .tile:hover .pic, .tile:focus-visible .pic { transform: translateY(-3px); }
  .pic img { width: 100%; height: 100%; object-fit: cover; display: block; }
  .noimg { display: flex; align-items: center; justify-content: center; height: 100%; padding: 8px; font-size: 13px; color: var(--muted); }
  .badge { position: absolute; top: 6px; right: 6px; background: rgb(0 0 0 / 72%); color: #fff; font-size: 12px; font-weight: 700; padding: 1px 7px; border-radius: 10px; }
  .cap { font-size: 12px; color: var(--muted); font-variant-numeric: tabular-nums; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .dim .pic { opacity: .5; }
  .dim:hover .pic { opacity: .85; }
</style>
