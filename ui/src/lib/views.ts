// Showing cards as pictures: the thumbnails grid and the carousel (Collection and
// Browse), the card's other side, and which view each page last used.

import { app, store } from "./app.svelte";

/** A card in the grid or the carousel: one you own, or a catalog printing. */
export interface ViewCard {
  /** Its key (catalog ID), which opens its page. */
  key: string;
  name: string;
  set: string;
  set_name: string;
  collector_number: string;
  image_uri: string;
  /** The line under it: its value and copies, or its price and whether you own it. */
  detail: string;
  /** A corner badge (×2), if any. */
  badge?: string;
  /** Dimmed: a card you don't own, among ones you do. */
  dim?: boolean;
}

/** The large picture for a card's usual one (a card shown big): Scryfall's large
 *  one; TCGdex's usual one is already large. */
export const largeImage = (uri: string) => uri.replace("/normal/", "/large/");

/** The small picture for a card's usual one (a list row): Scryfall's small one, or
 *  TCGdex's low one. */
export const smallImage = (uri: string) => uri.replace("/normal/", "/small/").replace(/\/high\.(webp|png|jpg)$/, "/low.$1");

/** The back of the game's cards (the back of every one-faced card), or "". */
export const cardBack = () => app.info?.games.find((g) => g.ID === app.game)?.CardBack ?? "";

/** A double-faced card's other face (Scryfall keeps it beside the front, under
 *  /back/); one-faced cards have none there, and show the card back instead. */
export const backImage = (uri: string) => (uri.includes("/front/") ? largeImage(uri).replace("/front/", "/back/") : cardBack());

/** The view a page shows, kept in the browser: `name` is the page's, `fallback` the
 *  first time. */
export function savedView<T extends string>(name: string, choices: readonly T[], fallback: T): T {
  const v = store(`${name}View`) as T | null;
  return v && choices.includes(v) ? v : fallback;
}
export const saveView = (name: string, v: string) => store(`${name}View`, v);
