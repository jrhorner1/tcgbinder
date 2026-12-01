<!-- Browse: every set in the catalog, newest first (?set= opens one): its cards in
     collector-number order, all of them or only the ones you own or are missing, as a
     list, thumbnails or the carousel. A card opens its page (?key=), owned or not. -->
<script lang="ts" module>
  import { api, gameAPI } from "../lib/app.svelte";
  interface CatalogSet { code: string; name: string; released: string; cards?: number }
  // The catalog's sets, loaded once per game.
  const catalogSets = new Map<string, Promise<CatalogSet[]>>();
  function loadSets(game: string) {
    if (!catalogSets.has(game)) {
      catalogSets.set(game, api<{ sets: CatalogSet[] }>("GET", gameAPI("/catalog/sets")).then((r) => r.sets, (e) => { catalogSets.delete(game); throw e; }));
    }
    return catalogSets.get(game)!;
  }
</script>

<script lang="ts">
  import { app } from "../lib/app.svelte";
  import { anyPrice, compareNumber, plural, sn, usd } from "../lib/format";
  import { go } from "../lib/router.svelte";
  import type { CardList, CatalogCard } from "../lib/types";
  import { savedView, saveView, type ViewCard } from "../lib/views";
  import CardPage from "../card/CardPage.svelte";
  import CardGrid from "../components/CardGrid.svelte";
  import Carousel from "../components/Carousel.svelte";
  import Thumb from "../components/Thumb.svelte";
  import ViewChoice from "../components/ViewChoice.svelte";

  let { params }: { params: URLSearchParams } = $props();
  const code = $derived(params.get("set") || "");
  const key = $derived(params.get("key"));

  const sets = $derived(loadSets(app.game));
  let text = $state("");
  const ownedSets = $derived(new Set((app.filters?.sets || []).map((s) => s.Code.toLowerCase())));
  const matching = (all: CatalogSet[]) => {
    const t = text.trim().toLowerCase();
    if (!t) return all;
    return [...all.filter((s) => s.code.toLowerCase() === t), ...all.filter((s) => s.code.toLowerCase() !== t && s.name.toLowerCase().includes(t))];
  };

  // The set's cards: every page of the catalog's search (Scryfall gives 175 a page),
  // shown as they come, in collector-number order.
  let cards = $state<CatalogCard[]>([]);
  let loading = $state(false);
  let error = $state("");
  $effect(() => {
    const c = code;
    cards = []; error = "";
    if (!c) return;
    let stop = false;
    loading = true;
    (async () => {
      let next = "";
      const all: CatalogCard[] = [];
      try {
        do {
          const page = await api<{ cards: CatalogCard[]; next?: string }>("GET", gameAPI(`/search?set=${encodeURIComponent(c)}&next=${encodeURIComponent(next)}`));
          if (stop) return;
          all.push(...page.cards);
          cards = [...all].sort((a, b) => compareNumber(a.collector_number, b.collector_number));
          next = page.next || "";
        } while (next);
      } catch (e) { if (!stop) error = e instanceof Error ? e.message : String(e); }
      if (!stop) loading = false;
    })();
    return () => { stop = true; };
  });

  // How many of each you own, from the collection (so it's up to date after adding one).
  let owned = $state<Record<string, number>>({});
  $effect(() => {
    void app.reloads;
    const c = code;
    if (!c) return;
    api<CardList>("GET", gameAPI(`/cards?set=${encodeURIComponent(c)}`)).then(
      (r) => { if (c === code) owned = Object.fromEntries(r.cards.map((x) => [x.key, x.copy_count])); }, () => {});
  });

  type Show = "all" | "owned" | "missing";
  let show = $state<Show>("all");
  const shown = $derived(cards.filter((c) => show === "all" || (show === "owned") === (owned[c.id] || 0) > 0));
  const have = $derived(cards.filter((c) => (owned[c.id] || 0) > 0).length);

  type View = "list" | "grid" | "carousel";
  const VIEWS = [["list", "List"], ["grid", "Thumbnails"], ["carousel", "Carousel"]] as [View, string][];
  let view = $state<View>(savedView("browse", ["list", "grid", "carousel"], "grid"));
  $effect(() => { saveView("browse", view); });
  const pictured = $derived<View>(app.settings?.show_images ? view : "list");

  const price = (c: CatalogCard) => { const p = anyPrice(c); return p ? usd(p) : ""; };
  const pictures = $derived(shown.map((c): ViewCard => {
    const n = owned[c.id] || 0;
    return { key: c.id, name: c.name, set: c.set, set_name: c.set_name, collector_number: c.collector_number, image_uri: c.image_uri,
      detail: [price(c), n ? `you own ${n}` : "not owned"].filter(Boolean).join(" · "), badge: n ? `×${n}` : undefined, dim: !n };
  }));

  const openCard = (k: string) => go("browse", { set: code, key: k });
</script>

{#if code && key}
  {#await sets then all}
    {@const s = all.find((x) => x.code === code)}
    <CardPage {key} back={{ label: `← ${s?.name || code.toUpperCase()}`, close: () => go("browse", { set: code }) }} />
  {/await}
{:else if code}
  {#await sets then all}
    {@const s = all.find((x) => x.code === code)}
    <p><a href="#/browse">← All sets</a></p>
    <h1>{s?.name || code.toUpperCase()}</h1>
    <p class="muted">{[code.toUpperCase(), s?.released ? `released ${s.released}` : "", s?.cards ? plural(s.cards, "card", "cards") : ""].filter(Boolean).join(" · ")}</p>
  {/await}
  <div class="controls">
    <ViewChoice bind:value={show} choices={[["all", "All"], ["owned", "Owned"], ["missing", "Missing"]]} label="Show" />
    <span class="muted count">
      {loading ? `Loading… ${cards.length.toLocaleString()} so far` : `You own ${have.toLocaleString()} of ${plural(cards.length, "card", "cards")}`}
      {#if have}· <a href="#/collection?{new URLSearchParams({ set: code })}">In your collection</a>{/if}
    </span>
    <span class="grow"></span>
    {#if app.settings?.show_images}<ViewChoice bind:value={view} choices={VIEWS} />{/if}
  </div>
  {#if error}<p class="error">{error}</p>{/if}
  {#if pictured === "grid"}
    <CardGrid cards={pictures} onopen={openCard} />
  {:else if pictured === "carousel"}
    {#if pictures.length}<Carousel cards={pictures} remember="browse:{app.game}:{code}" onopen={openCard} />{/if}
  {:else}
    <div class="rows">
      {#each shown as c (c.id)}
        {@const n = owned[c.id] || 0}
        <button type="button" class="row" class:dim={!n} onclick={() => openCard(c.id)}>
          <Thumb card={c} />
          <span class="text"><span class="name">{c.name}</span><span class="meta muted">{sn(c)}</span></span>
          <span class="right"><span>{price(c)}</span><span class="muted">{n ? `own ${n}` : ""}</span></span>
        </button>
      {/each}
    </div>
  {/if}
  {#if !loading && !shown.length && !error}<p class="muted">{show === "owned" ? "You don't own any of this set's cards yet." : show === "missing" ? "You have every card in this set." : "The catalog has no cards for this set."}</p>{/if}
{:else}
  <h1>Browse</h1>
  <p class="muted">Every set in the catalog, newest first. Open one to see all its cards, whether you own them or not.</p>
  <input class="find" type="search" placeholder="Find a set: name or code" aria-label="Find a set" bind:value={text} />
  {#await sets}
    <p class="muted">Loading the sets…</p>
  {:then all}
    {@const found = matching(all)}
    <div class="rows sets">
      {#each found as s (s.code)}
        <a class="row" href="#/browse?{new URLSearchParams({ set: s.code })}">
          <span class="text"><span class="name">{s.name}</span><span class="meta muted">{[s.code.toUpperCase(), s.released?.slice(0, 4), s.cards ? plural(s.cards, "card", "cards") : ""].filter(Boolean).join(" · ")}</span></span>
          {#if ownedSets.has(s.code.toLowerCase())}<span class="mine">in your collection</span>{/if}
        </a>
      {/each}
    </div>
    {#if !found.length}<p class="muted">No set's name or code has “{text}”.</p>{/if}
  {:catch e}
    <p class="error">{e.message}</p>
  {/await}
{/if}

<style>
  .controls { display: flex; flex-wrap: wrap; gap: 12px; align-items: center; margin: 8px 0 18px; }
  .controls .grow { flex: 1; }
  .count { font-size: 13px; }
  .find { width: min(420px, 100%); margin-bottom: 14px; }
  .rows { display: grid; gap: 2px; }
  .row { display: flex; align-items: center; gap: 12px; padding: 8px 10px; border-radius: 8px; border: 0; background: none; text-align: left; color: var(--text); text-decoration: none; font: inherit; }
  .row:hover { background: var(--panel-2); }
  .row .text { display: grid; flex: 1; min-width: 0; }
  .row .name { font-weight: 500; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .row .meta { font-size: 13px; }
  .row .right { display: grid; justify-items: end; font-size: 13px; font-variant-numeric: tabular-nums; }
  .row.dim .name { color: var(--muted); }
  .sets .row { padding: 10px; }
  .mine { font-size: 12px; color: var(--green); white-space: nowrap; }
</style>
