<!-- How a page shows its cards: a small segmented control (Table, Thumbnails, Carousel). -->
<script lang="ts" generics="T extends string">
  let { value = $bindable(), choices, label = "Show as" }: { value: T; choices: [T, string][]; label?: string } = $props();
</script>

<div class="views" role="radiogroup" aria-label={label}>
  {#each choices as [v, name] (v)}
    <button type="button" role="radio" aria-checked={value === v} class:on={value === v} onclick={() => (value = v)}>{name}</button>
  {/each}
</div>

<style>
  .views { display: inline-flex; background: var(--panel-2); border: 1px solid var(--line); border-radius: 9px; padding: 2px; gap: 2px; }
  .views button { border: 0; background: none; padding: 5px 11px; border-radius: 7px; color: var(--muted); font-size: 13px; }
  .views button:hover { color: var(--text); }
  .views button.on { background: var(--raised); color: var(--text); box-shadow: 0 1px 2px rgb(0 0 0 / 25%); }
</style>
