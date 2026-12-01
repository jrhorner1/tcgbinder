<!-- A card's picture that turns over: its front, or (flipped) its other face, or the
     card back for a card with one face. The back is loaded ahead, so it's there when the
     card turns. -->
<script lang="ts">
  import { backImage, CARD_BACK, largeImage } from "../lib/views";

  let { uri, name, flipped = false, large = true }: { uri: string; name: string; flipped?: boolean; large?: boolean } = $props();
  let back = $derived(backImage(uri));
  // A double-faced card's /back/ picture that isn't there: show the card back.
  let noBack = $state(false);
  $effect(() => { void uri; noBack = false; });
</script>

<div class="flip" class:flipped>
  <img class="face front" src={large ? largeImage(uri) : uri} alt={name} loading="lazy" decoding="async" draggable="false" />
  <img class="face back" src={noBack ? CARD_BACK : back} alt="" loading="lazy" decoding="async" draggable="false" onerror={() => { noBack = true; }} />
</div>

<style>
  .flip { position: relative; width: 100%; aspect-ratio: 488 / 680; transform-style: preserve-3d; transition: transform .5s cubic-bezier(.3, .7, .3, 1); }
  .flip.flipped { transform: rotateY(180deg); }
  .face { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; border-radius: 4.5%; backface-visibility: hidden; -webkit-backface-visibility: hidden; background: var(--panel-2); user-select: none; }
  .back { transform: rotateY(180deg); }
</style>
