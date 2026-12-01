// Showing cards as pictures: the thumbnails grid and the carousel (Collection and
// Browse), the card's other side, and which view each page last used.

import { store } from "./app.svelte";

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

/** Scryfall's large picture for its normal one (a card shown big). */
export const largeImage = (uri: string) => uri.replace("/normal/", "/large/");

/** The back of a Magic card, as Scryfall has it: the back of every one-faced card. */
export const CARD_BACK = "https://backs.scryfall.io/large/0/a/0aeebaf5-8c7d-4636-9e82-8c27447861f7.jpg";

/** A double-faced card's other face (Scryfall keeps it beside the front, under
 *  /back/); one-faced cards have none there, and show CARD_BACK instead. */
export const backImage = (uri: string) => (uri.includes("/front/") ? largeImage(uri).replace("/front/", "/back/") : CARD_BACK);

/** The view a page shows, kept in the browser: `name` is the page's, `fallback` the
 *  first time. */
export function savedView<T extends string>(name: string, choices: readonly T[], fallback: T): T {
  const v = store(`${name}View`) as T | null;
  return v && choices.includes(v) ? v : fallback;
}
export const saveView = (name: string, v: string) => store(`${name}View`, v);
