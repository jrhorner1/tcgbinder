# User guide

TCG Binder keeps your trading card collection on your own device, looks cards up
(Magic on Scryfall, Pokémon on TCGdex), and tracks what you paid, what it's worth, and
how complete your sets are.
The same app runs on the desktop (macOS, Windows, Linux) and in a web browser
(`tcgbinder --web`), with the same pages everywhere. iPhone and iPad have their own app
over the same collection (see On iPhone and iPad).

On the desktop (and in a wide browser window) the sidebar has **Home**, your
collection (**Magic**), **Browse**, **Statistics**, **Lists**, **Tools** and **Settings**, with
**Add…** and **Scan a card** below them. In a narrow browser window the tab bar at the
bottom has **Home**, **Cards**, **Add**, **Lists**, **Tools** and **Settings**. The search box at the top of
every page searches your cards and the catalog (see Search).

**Games.** TCG Binder keeps a collection for each game: **Magic: The Gathering** and
**Pokémon**. Choose one with the menu under the app's name (at the top in a narrow
window; on iPhone, the stack button at the top right of Home). Each has its own cards,
lots, lists and price history; every page shows the game chosen.

**Pokémon** works like Magic, with its own finishes (**Normal**, **Holo**, **Reverse
Holo** and **1st Edition**), and **Type** and **Category** filters and statistics.
Prices are TCGplayer's, which TCGdex carries; TCGdex has them only card by card, so the
daily price refresh takes a few minutes for a large collection, and a card added from
a search is priced as it's added. Pokémon TCG Pocket's digital cards are left out.
For now Pokémon has no price history to load and no card scanning; its value chart
starts the day you add cards.

## Home

- **Tiles:** total cards (with unique cards and sets), price paid, market value, and
  gain/loss. Gain/loss is for the cards you hold; once you've sold cards, its detail
  line adds the gain realised by this year's sales.
- **Value Over Time** (30 days, 90 days, 1 year or all):
  - *Market value* uses real daily prices. Up to 90 days come from MTGJSON, then one
    point is added for each day the app runs.
  - *Price paid* is a running total by acquired date.
  - Before recorded prices begin, a grey line estimates value at today's prices.
- **Set Completion:** distinct collector numbers owned out of each set's size: by
  default the printed set, as the number on the cards says ("123/280": Core Set 2019
  has 280, though Scryfall lists 314 with its variants and extras). Only plain numbers
  up to that size count. **Settings → Set completion** can count every card instead.
  Sets without a printed size count every card. Click a
  set to open it.
- **Value by Set** and **Most Valuable Cards.** Click a set or card to open it.

Long jobs (importing, refreshing prices, loading price history) show their progress in
the status line at the bottom. Confirmations, such as before deleting, appear in the
app's own dialog. Every row in a list can be reached with Tab and opened with Enter.

Prices refresh automatically: at startup, then whenever the stored prices are from an
earlier day (checked hourly). **Settings → Update prices** can make that weekly or
manual-only, and **Tools → Refresh prices now** refreshes on demand. When prices
change in the background, the open page updates itself (unless you're typing).

Scryfall has no prices for cards printed in other languages, so a non-English card is
valued at the price of the English printing with the same set and collector number.
Such cards say **English price** in the lists and on the card page. A card with no
English printing (some promos) stays unpriced. An imported non-English card is priced
as soon as the import finishes.

## Collection

- **Table:** the collection is a table, like a spreadsheet: a row per card, with its
  picture, name, set and number, how many copies you have, their finish, condition,
  the purchase (lot) they came from, the price paid for each, tags, and what they're
  worth. A card whose copies differ (two conditions, say) shows a row under it for
  each group of copies (copies alike in every way: finish, condition, price paid,
  date, lot and tags); ▾ closes them and ▸ opens them again. **Columns…** chooses which columns show (Language is
  off at first). The table scrolls within itself, so its headings and
  the Name column stay in view, and it stays quick however many cards you have.
- **Thumbnails** and **Carousel** (beside **Sort**) show the same cards as pictures
  instead, when Settings shows card images; the choice is kept. Thumbnails is a grid,
  with how many copies and their value under each; click one to open it. The carousel
  shows one card at a time, the ones either side turned away: scroll or swipe sideways
  (a mouse wheel works too) or press ← and →, click the middle card or press Space to
  turn it over, and Enter or **Open its page** opens it. Ticking cards, and changing
  them in place, are in the table.
- **Changing cards:** every cell but Name, Set and Value changes right where it is:
  click it (or Tab to it), change it, and it's saved. ↑ and ↓ move to the same cell
  in the row above or below.
  - On a copy's row, the change is to that group of copies. On a card's row, it's to
    all its copies the filters show: a cell reads *Mixed* when they differ, and
    choosing a value makes them all the same. Quantity changes on a card's row only
    when it has one group.
  - **Purchase** puts the copies in a lot, or takes them out (—): in a lot, copies
    take its date and their share of its price, so Paid each and Acquired can't be
    changed there.
  - **Tags:** type a tag and press Enter to add it; Backspace in the empty box takes
    off the last one, and × takes off any. Click a tag's name to add it to the
    filters, so clicking two tags shows the cards with both. On a card's row, a faded
    tag is on only some of its copies.
  - **Split** moves one copy into a group of its own, to tag it or change its
    condition apart from the rest; the card's rows open so you see both groups.
    Pressing it again moves another copy into that
    same group. Once the new group is changed, it's kept apart, and the next split
    starts another group. A split that's never changed goes back with the others
    when the app is reopened, since identical copies are kept together.
  - **Merge into…** (on a group's row, when the card has another group in the same
    lot, or in no lot) joins the group to the one you choose: its copies take that
    group's finish, condition, price paid, date and tags, and the two become one.
  - **Sell…** records a sale of some of the group's copies (see Selling cards), and
    **✕** deletes the group's copies, after asking.

  The status line says what changed, with **Undo**. A card's name opens its page, for
  changing its printing, watching its price or adding it to a list.
- **Sort:** click a column's heading (Name, Set, Qty, Paid each, Acquired, Tags,
  Value) to sort by it, and again to turn the order around. The **Sort** menu has
  every order: name, set (release date, then
  collector number), number, price of one copy, value of every copy, gain or loss
  (cards with no price paid last), price paid, quantity, acquired date (the earliest
  purchase; undated cards last), release date, rarity, or tag. Choosing a sort starts with the most first, except for name and
  number. Until you choose one, the list follows **Settings → Card order**.
- **Filter:** filter the list by name, set, collector number or tag, and by set,
  color, rarity, finish and **Bought in** (a lot, or **No lot** for copies bought on
  their own). With **Bought in** or a tag chosen (or a tag excluded, or **Untagged**),
  each card shows only its copies that match (bought that way, carrying the tag), and
  the table's totals count only those; "+N" beside a card's name says how many of its
  other copies are hidden. **More filters** adds color identity, mana value, condition (any copy in
  it), language, type ("creature" matches every type line with it), price of one copy
  (from and to), acquired date (any purchase in the range), a minimum number of
  copies, and cards that have a copy with no price paid, or a copy with no market
  price. Each filter in use shows as a chip
  under the filters; click the chip to remove it.
- The line under the filters counts unique cards, cards and sets, and adds up the
  market value and price paid of the cards shown. **Clear filters** shows everything
  again and keeps the sort. Sort and filters are part of the page's address, so a
  bookmark keeps them.
- **Set pages:** choose a set in the **Set** filter, or click a set on Home. Above the
  set's cards, they show its completion and value, with two buttons:
  - **View the N missing cards** opens a page of the cards you don't own yet, loaded
    from Scryfall and following the Set completion setting. It says what one of each
    would cost at market price, sorts by number or most expensive first, and has
    **To list…** and **Add…** beside each card (click a card to search its
    printings).
  - **Create a list of missing cards…** (also on that page) asks for the list's name,
    "Core Set 2019 Missing" to start with, and makes a list with one of each missing
    card, then opens it.

A card's page replaces the list; **← Collection** returns to it. A printing you don't
own (opened from the catalog in the search at the top) has the same page without your
copies: its picture, rules text, details and prices, **Watch price…**, **Add to
list…**, the printings of it you do own, and **Add to collection…**, which opens the
Add dialog on that printing and then shows the card as yours. On a phone the table
shows each card's name, quantity and value; tap a name for its page, where every
column is. In the desktop and iPhone apps, **View on Scryfall** and other links to
websites open in your browser.

### Editing a card

Each printing you own appears once. Its copies are grouped by **finish**, then
**condition**, and each condition keeps a list of **purchases**: how many copies,
the price paid for each, the date acquired, and its tags. For example, two near-mint normal
copies bought for $0.10 and $0.12 are two purchases, so price paid and value over
time stay exact.

- **The picture** on the card's page turns over when clicked (or **Turn over**): a
  double-faced card shows its other face, any other card the card back. **Look closer**
  opens it full screen: scroll or pinch to zoom (up to 4×), drag to move around,
  double-click to zoom in or out, + and − and 0 too; Esc or ✕ closes it.
- **Your Copies** on the card's page is the collection's table for just this card,
  with a row for each group of copies, changed the same way. **+ Add copies…** opens
  the Add dialog on this card.
  - The finish menu lists only the finishes that printing comes in ("Normal",
    "Foil", "Etched").
  - Copies with the same finish, condition, price, date, lot and tags are one group;
    a difference in any keeps them apart.
- **Language** is shown on every card. It belongs to the printing, so to change it,
  use **Change printing…**.
- **Change printing…** moves every copy to another printing of the same card (for
  example, a different set or language) without deleting and re-adding it. The
  **Language** menu shows the printings in that language (the card's own at
  first). Each purchase keeps its condition, price paid, date and tags; a finish the
  new printing doesn't come in becomes its first finish.
- **Raw data** shows the card exactly as stored, as JSON.
- **Delete** removes every copy, after asking.

### Changing many cards at once

Every card in the collection table has a tick box:
1. Narrow the list with the search box and the filters.
2. Tick cards one by one, or **Select all N** to tick everything the filters show.
   Ticks stay while you change filters, so you can build up a selection from several
   searches; the bar above the table (it stays in view as you scroll) says how many
   are ticked and how many the filters hide. **Clear** unticks everything.
3. Change a cell on any ticked card's row: the change is made to every ticked card
   (to the copies the filters show). Condition, finish, purchase, price paid, date
   and tags all work this way. **Delete…** deletes the ticked cards.

The status line then offers **Undo**, which puts the cards back as they were. For a
delete, Undo restores the backup taken first, as long as nothing else has changed the
collection since; otherwise use **Tools → Restore a backup…**. Imports offer Undo the
same way.

### Tags

Tags are your own labels on the copies you own, such as "binder A", "elves deck",
"for sale" or "to grade", to filter, sort and total the collection by. A tag belongs
to a purchase, so four copies of a card in a deck and two in a binder can be tagged
differently. There is no list of tags to keep: the tags that exist are the ones on
your cards, and a tag disappears when it is removed from its last card.

- **Adding tags:** in the collection's Tags column (or a card's page), type a tag and
  press Enter; Backspace in the empty box removes the last one, and × removes any. Tags you already use are suggested. A tag
  can be up to 40 characters, without commas or semicolons, and can't start with
  `lot:` (the app keeps lots that way), and a purchase can have up to 20. Tags ignore case: "Binder A" and "binder a" are one tag, kept in the
  spelling first used. To tag some copies apart from the rest, **Split** moves
  one copy to a group of its own; then tag that group. The Add page has a tag box too, and keeps its tags for the next card, so
  a stack going to one place is tagged once. Tick cards to add or take off a tag on
  many at once.
- **In the table:** the Tags column shows each card's tags; click one to show the
  cards with that tag. **More filters → Tags** lists every tag
  with its number of cards: click a tag to show cards with it, again to show cards
  without it (struck through), a third time to clear it. With two or more chosen,
  choose **All of these** or **Any of these**. **Untagged** shows cards with a copy
  that has no tags. The search box finds tags too, and **Sort: Tag** orders cards by
  their first tag, untagged cards last.
- **Tools → Tags…** lists every tag with how many cards and copies carry it, what
  they're worth and what they cost (counting only the tagged copies), and the
  untagged copies. **Rename…** changes a tag everywhere; renaming it to a tag you
  already have combines the two (the app asks first). **Delete…** removes a tag from
  every card. Both offer Undo, and a backup is taken first.
- **Statistics** has a Tags table with the same totals.
- **Import and export:** an import preview can tag every card in the import. The CSV
  export has a Tags column (tags joined with "; "), and imported files with a Tags,
  Tag, Labels or Label column bring their tags in; a tag that can't be used is
  skipped and the preview says how many. Selling copies remembers their tags, and
  undoing the sale puts them back with them.

## Adding cards

**Add…** in the sidebar (on a phone, the **Add** tab) opens the Add dialog, ready to
add a card. Set the price paid each, the date and any tags once at the top; they're
used for every card you add until you change them. Then search the catalog by name
(the search box is ready to type in when the dialog opens). To keep to one set, choose
it in the set box beside the search (type its code or name), or put the set code after
the name ("Shock M19"; a set code is the last word, with a digit or in capitals).
Every printing is listed, with what it's worth and how many you own; set the quantity,
finish and condition on a printing's row and press **Add**. The condition stays for
the next card, while the finish goes back to normal. After **Add** the search text is
selected, so you can type the next card's name straight away or add another printing
from the same results. What you've added is listed under **Added just now**. **Done**
closes the dialog and shows the collection.

- **Searching:** a name is searched as a phrase, so "sol ring" finds Sol Ring and not
  every card with "sol" and "ring" somewhere in its name. If the phrase finds
  nothing, the words are searched anywhere in a name. Scryfall's search syntax (such
  as `t:goblin cmc<=2`, or a name in quotes) is used as typed.
- **Adding a printing you already own** adds a purchase to it (or to a matching
  purchase with the same finish, condition, price, date and tags).
- **Paste a list…** takes a card list, one card per line, as decklists from
  Moxfield, Archidekt or MTG Arena write them: `4 Lightning Bolt`,
  `4x Lightning Bolt`, `4 Lightning Bolt (M11) 149`, `4 Lightning Bolt [M11] 149`, with
  `*F*` or `(foil)` at the end for foil (after a set, a plain `F` works too, as in
  `2 Shock [M19] F`; `E` or `*E*` for etched). Headings such as "Sideboard" and comments
  (`//`, `#`) are skipped. It shows the same preview as an import before anything is
  saved. Import accepts such a list as a file too.
- **From the search at the top:** a catalog card's **Add…** opens the dialog on that
  card, from a name or a rules-text match.
- **Missing cards:** on a set's missing cards page, **Add…** beside a card adds it
  without leaving the page.

## Adding a pack, bundle or lot

When you buy cards together for one price (a booster pack or box, a bundle, a deck
builder's toolkit, an eBay lot), record the purchase once and the app works out each
card's price. In the Add dialog, press **📦 A pack, bundle or lot…** beside the
title; the **×** beside it goes back to adding a card. The form starts blank:
- **Fill in:** small buttons (Booster pack, Booster box, Collector booster box,
  Bundle, Prerelease kit, Deck builder's toolkit) fill in what that product usually
  holds, and the name if it's empty. Change anything that's different.
- **Name, total paid and date bought.** Every card in the lot gets the date.
- **What's in it:** packs × cards per pack (14 if left blank), other cards (a promo,
  a toolkit's cards, or the count of a bulk lot), and basic lands. Basic lands don't
  take a share of the cost unless you tick **Lands share the cost** (it's also on the
  lot's **Edit**).
- **Split the cost:**
  - **By each card's market value** (the default): a card worth more costs more. If
    the lot's cards are worth $80 and it cost $55, each card is costed at 68.75% of
    its market price. A card without a price is valued at the average of the lot's
    cards of its rarity.
  - **Evenly:** every card costs the same, kept to four decimal places so the lot
    adds up to its total ($38 for 500 cards is $0.0760 each).

**Start entering cards** keeps the dialog open on the lot: it shows how many cards are
entered ("37 of 504 entered") and what each costs so far. Search and add the lot's
cards as above (or **Paste a list…**); they belong to the lot, which sets their price
and date. Until it's finished they carry an even share. **Pause** closes the dialog;
**Finish** works out a value split from that day's prices (refreshing older ones
first), showing what each card will be costed at before saving. If you entered fewer
cards than counted, it asks whether to spread the total over the cards entered.

An unfinished lot shows as a banner above the collection, on any device sharing the
data folder, with **Keep adding** and **Show its cards**. Choosing a lot in the
collection's **Bought in** filter (or clicking a 📦 badge) shows its cards with the
lot's figures above them: what it cost, what its cards are worth now, how many are
entered, and the gain or loss, with **Keep adding** (or **Add more** for a finished
lot), **Finish**, **Reprice at today's prices** (finished value-split lots), **Edit**
(changing the total, count, date or split reprices the cards) and **Delete** (keep
the cards with their prices, or delete them too).

- **Cards you already own** can join a lot: choose it in the **Purchase** column, on a
  group of copies or a card's row (or on a ticked card's row, to put every ticked
  card's copies in). The copies take the lot's date and their share of its price (the
  lot is repriced), and copies that were in another lot leave it.
- **A list of cards you already own** (a product's contents list, such as a deck
  builder's toolkit's): while entering the lot, choose **Paste a list…**, then **Cards
  already in my collection**, and **Find them in my collection**. Each line is matched
  to copies in no lot: copies already in a lot are never moved, so one list can't take
  cards from another lot. A line with a set code (and number) takes that printing; a
  line with only a name takes the printings released by the lot's date first. The
  preview shows what each line found and what's short, before anything moves; **Put …
  in** moves them, and **Add the cards not found as new…** imports the rest into the
  lot as new cards.
- **A lot that no longer exists:** copies can still be marked as bought in a lot
  whose record is gone (restoring a backup taken before the lot was deleted brings
  them back like that). Their **Purchase** cell says "a deleted lot", and Home and the
  collection show a notice for each such lot: **Recreate the lot** makes it again
  from those copies, finished, as "Recovered lot" (rename it and set its total with
  **Edit**), and **Take them out of the lot** leaves them in no lot at the prices they
  have.
- **Taking copies out:** choose **—** in the **Purchase** column. The copies keep the
  price and date the lot gave them, and the lot's other cards are repriced. Deleting
  a lot's copies reprices it too.

## Selling cards

To record a sale, choose **Sell…** on the group of copies in the collection (say how
many and what each sold for, and any fees), or open the card and choose **Sell…**
under the purchase the copies came from for the full form. Say how many copies, what each sold for, the date, any fees for the whole
sale, and a note (where or to whom). The dialog shows the gain as you type: what they
sold for, less fees and what you paid. The copies leave your collection (a card with
none left leaves the list), and the sale is kept even after the card is gone.

The earnings page (`#/earnings`; no longer linked from Tools) lists your sales, newest first, for all years or one year: what
they sold for, fees, what the copies cost, and the gain, in total and by month. Copies
with no price paid count toward what you sold for, but their gain is unknown, so they
are left out of the cost and gain totals (the page says how many). **Undo…** on a sale
either puts the copies back in your collection as the purchase they were, or deletes
only the record and leaves them sold.

Deleting a card is still the way to correct a mistake; it records no sale.

## Statistics

**Statistics** (in the sidebar; on a phone, **Tools → Statistics…**) breaks the
collection down:

- **By price of one copy:** under $1, $1 to $5, $5 to $20, $20 to $100, and $100 and
  up (plus cards with no price), each with its copies, market value and share of the
  collection's value.
- **Rarity, finish, condition, language, release year, color and card type:** copies
  and market value for each. A card counts under each color and type it has, plus
  Multicolor for two or more colors. Finish and condition count the copies in each.
- **By month acquired:** copies and money spent, newest first (the last 12 months,
  with **Show all**). Copies without an acquired date are left out, and the page
  says how many.
- **Most copies:** the 10 cards you have the most copies of.

Click a row (all but release year) to see those cards in the collection list, with
the matching filter.

## Lists and decks

**Lists** (in the sidebar, and in a phone's tab bar) keeps decks and want
lists. Each list shows how many of its cards you own, what the missing ones would
cost at market price, and what the whole list is worth.

- **New list** makes one. **Add to list…** on the Add dialog's card form, or **To
  list…** on a set's missing cards page, puts a card on a list (or a new one).
  **Create a list of missing cards…** on a set makes a list of every card you don't
  own yet.
- **Take cards off this list once I own them**, on a list's page, crosses cards off
  for you: a card leaves the list as soon as you own as many as it wants, however you
  added them (Add, an import, another device). Lists of missing cards start with it
  on; untick it to keep owned cards on the list.
- **Paste a list…** on a list's page adds a decklist as Moxfield, Archidekt or MTG
  Arena export it. A line with a set (and number) wants that printing; a line with
  just a name counts any printing as owned.
- A list's cards are a table like the collection's, with the collection's filters
  where they apply to a card on a list (name, set, color, rarity, finish, language,
  type, price), plus **Owned** (missing or owned). Click a heading to sort by it.
  Each row says how many you own of how many you want; change **Wanted**, **Finish**
  or **Any printing** in place. With **Any printing** ticked, every printing with the
  card's name counts; otherwise only that printing (and, for a foil entry, only foil
  copies). ✕ removes an entry, and ticking rows then **Remove…** removes several;
  both offer **Undo** (removed entries come back at the end of the list). **Add…**
  on a missing entry opens the add form.
- **Rename**, **Notes**, **Export** (the list as decklist text, which Paste a list
  reads back) and **Delete** (the cards in your collection stay).

The cards on lists get their prices refreshed along with your collection.

## Watchlist and price alerts

**Watch…** on the Add page's card form, or **Watch price…** on a card you own,
watches a card's price in one finish. Choose when to be alerted:

- **It moves by (%)**: a rise or fall of that percentage from the price when you
  started watching (or last reset);
- **It reaches or passes ($)**, or **It falls to or under ($)**: a price line.

Prices are checked when the app refreshes them (each day, or as **Settings → Update
prices** says), so alerts appear while the app is open or the next time you open
it. There is no email or text message. An alert fires when a refresh takes the price
past the line; a rule the price already meets fires the next time it crosses.

Alerts show in a **Price alerts** box on Home, and the desktop and iPhone apps also
post a system notification. **Dismiss** hides an alert, keeping the starting price:
it fires again only if the price comes back and crosses again. **Reset** measures
from today's price from now on. **Tools → Watchlist…** lists every watched card with
its starting price, today's price, the change and the alert, with **Change…**,
**Reset** and ✕ (stop watching).

## Sealed product

**Tools → Sealed product…** keeps boxes, bundles and decks you hold unopened. No free
source prices sealed product, so you enter each item's value yourself.

**Add sealed product** asks for a set code; **Find products** lists that set's
products (from MTGJSON) to choose from, or you can type a name. Then the quantity,
the price paid each, the date, the value each and a note. A value is dated the day
you enter it, and values older than 90 days (or not entered yet) are marked so you
know to look them up again. **Look up a price ↗** opens a shop's page for the
product when MTGJSON has one.

The page totals the items, what you paid and what they're worth. Its gain/loss
covers the items with both a price paid and a value. Sealed product isn't part of the
cards' market value or the value chart on Home; Home adds a line under Market Value,
"plus $X sealed", that links here.

## Scanning cards

**Scan a card** (in the Add dialog, and in the sidebar) identifies a physical card.

- **Use the camera:** hold the card inside the frame. The app reads it a few times a
  second and captures once two readings in a row agree, so there's nothing to press.
  On iPhone the camera starts as soon as you open Scan.
- **Choose a photo…** reads a photo instead (on iPhone: from your library, a new
  photo, or Files).

How it works: Apple's Vision framework finds the card, straightens it and reads its
text on your device, so scanning works in the macOS and iPhone apps (and in the web
app when it runs on a Mac). Scryfall has no image search, so the card is then looked
up by what's printed on it:
- On cards printed since 2014, the bottom-left corner shows the set code and
  collector number (e.g. `156/280 C` / `M19 • EN`). That identifies the exact
  printing, and the name confirms it.
- Older cards only show their name, so you choose the printing. Printings from
  around the card's copyright year, in the card's language, are listed first.

The result lists the printings it could be, with the add form for the first one.
When the printing is certain (the set and collector number were read), a single
button adds one copy with the finish and condition you used last. After adding, the
camera starts again for the next card. **Search by hand** helps when the card was
misread.

Tips: good light without glare on the name and the bottom-left corner, and the whole
card in view. Scanning can't tell foil from non-foil, so set the finish yourself.

## Browse

**Browse** lists every set in the catalog, newest first, with how many cards each has;
"in your collection" marks the ones you have cards from. Type in **Find a set** to find
one by name or code. Open a set to see all its cards in collector-number order, owned
or not: **All**, **Owned** or **Missing**, shown as a **List**, **Thumbnails** or the
**Carousel** (the last choice is kept). Cards you don't own are dimmed; ×2 says how many
you own. Click a card for its page, where **Add to collection…** adds it; **← the
set's name** goes back. The carousel starts at a set's first card, and after that at
the card you were on.

## Search

The search box at the top of every page searches as you type, by names and by rules
text:
- **In your collection** lists your cards whose name, set, number, tags or rules text
  has every word you typed. Cards named with the words come first; a card found only
  by its rules text says "in its rules text". Click one to open it; **Show all N**
  opens the full search page.
- **In the catalog** lists printings from Scryfall whose names match, then, under
  **Rules text mentions it**, cards whose rules text has the words as a phrase ("draw
  a card"), one per card. Click one to open its page; **Add…** beside it opens the Add
  dialog on that printing.

Press **/** anywhere to jump to the box, and Escape to close the results. Clearing the
box on the search page goes back to the page you searched from. Enter shows the full
search page: your whole collection across every game, the first 200 matches per game,
with **Search the catalog** to add a card that isn't there. (The collection's own
filter box searches names, sets, numbers and tags, not rules text.)

## Tools

The Tools page works on the selected game:
- **Import…:** CSV exports from EchoMTG, ManaBox, Moxfield, Deckbox, TCGplayer,
  Dragon Shield, Archidekt and others (for Pokémon: Collectr, the TCGplayer app and
  others), this app's own CSV, or a collection `.json` exported from this app.
  Cards you already own gain the imported purchases. See **Importing** below.
- **Export…:** asks which kind of file, then saves the whole collection. The desktop
  app asks where to save it (starting in your Downloads folder); the iPhone app saves
  it to its folder in the Files app; the web app downloads it.
  - **Collection file:** the collection exactly, with its lots, which Import accepts.
    Use it for backups and moving to another device: importing it adds the lots its
    cards were bought in, unless you already have them.
  - **CSV:** every card for spreadsheets and other collection apps, one row per
    purchase: name, set code and name, collector number, language,
    finish, condition, quantity, price paid, acquired date, tags, rarity, market
    price and Scryfall ID. Other apps can match the cards on the Scryfall ID, or on
    set code and collector number. Import reads it back.
- **Export…** under the collection list's filters exports just the cards the list
  shows, in its order, and just the copies it shows (filtered to foil, only the foil
  copies), as CSV or as a valuation report (a page listing the cards by
  set with their value, to print or save as a PDF).
- **Tags…:** every tag, with Rename and Delete (see Tags).
- **Restore a backup…:** a copy of the collection and its lots is saved before every
  import, bulk edit, bulk delete, restore, tag rename, tag delete and deleted lot,
  and when deleting all data if you choose to keep one; the last 10 are kept. The
  list shows when each was taken, before what, and how many unique cards and lots it
  holds. Restoring one replaces the collection and the lots (the current ones are
  backed up first, so you can go back). A backup marked "no lots" was taken before
  backups kept lots: restoring it leaves your lots as they are.
- **Refresh prices now** and **Load/Update price history**, with when each last ran.

## Importing

Choose a file on **Tools → Import…** and press **Preview**. The app reads the file and
matches every row to its exact printing on Scryfall (a minute or so for a large
file), then shows what importing would do, before anything is saved:
- how many cards and printings the file holds, how many you don't own yet and how
  many add to cards you own, and the total price paid;
- warnings about the file's columns: no quantity column (so every row counts as one
  copy), or a price or date column that mostly couldn't be read;
- rows matched by name only, whose printing may differ, so you can check them;
- rows that matched no card. **Download the unmatched rows** saves them as a CSV with
  the file's header, to fix and import again.

**Tag every card in this import** puts tags on everything the import adds (optional).
**Import N cards** saves them; **Cancel** saves nothing. A preview waits 15 minutes.

Files with separate regular and foil quantity columns ("Reg Qty" and "Foil Qty")
import as non-foil and foil copies. EchoMTG's export lists one copy per row; its
foil, condition, language, price acquired and date acquired columns are all
imported.

**Pokémon** files are matched on TCGdex by set, collector number and name, so a CSV
needs at least a name column, and set and number columns to tell printings apart.
- A row is never guessed: when the name fits several cards and the set or number
  doesn't settle which, it's listed with the unmatched rows, with the reason.
- Only English cards are imported; rows in other languages are listed as unmatched.
- Rows for other games (Collectr keeps several in one file) are left out, with a note.
- A graded card keeps its grade as a tag, e.g. "PSA 9".
- Pasted card lists aren't read for Pokémon yet.

## Settings

Changes save as you make them and apply to every game. They're stored in
`settings.json` in the app's own folder (see below), so each device keeps its own,
and the desktop and web apps on one computer share them.

| Setting | Choices | Default |
|---|---|---|
| Theme | Match system, Light, Dark | Match system |
| Text size | Small, Normal, Large, Larger | Normal |
| Card images | show or hide (saves data on metered connections) | shown |
| Card order | The collection list's order until you choose one in its Sort menu: By name, By set (newest or oldest first), Most valuable first | By name |
| Set completion | What a set's completion counts: the printed set (collector numbers up to the size printed on the cards), or every card Scryfall lists, variants too | The printed set |
| Value chart | 30 days, 90 days, 1 year, All time (also changed by the chart's buttons) | 90 days |
| Update prices | Daily, Weekly, Only when I ask | Daily |
| Price history | load automatically the first time (desktop and web; phones ask) | on |
| Adding cards: condition | NM, LP, MP, HP, DMG | NM |
| Adding cards: acquired date | Today, Leave blank | Today |
| Ask before deleting cards | on or off | on |
| Log detail | Debug, Info, Warnings, Errors only (`--log-level` overrides it) | Info |

Settings also shows the data folder (see below), the version, and **Restore
defaults**.

**Delete all data…**, under the data folder, deletes your whole collection and
everything with it: lots, sales, lists, the watchlist, sealed product and price
history, for every game. Your settings stay. It asks first: type **delete** to
confirm. **Keep a backup of the collection** (ticked at first) backs the collection up
before deleting, so **Tools → Restore a backup…** can bring it back with its lots;
sales, lists, the watchlist and sealed product aren't in the backup. Unticked, the backups
are deleted too, and nothing can be brought back.

## On iPhone and iPad

The iPhone app has the same features, laid out for a phone:

- **Tabs:** **Home**, **Cards** and **Lists**, **More** (Lots, Watchlist, Tags, Import
  & Export, Sales, Sealed product, Backups and Settings), and the round **Search** button.
  The **+** at the top of Home and Cards adds cards, and has **Scan**.
- **Search** looks up any card, whether you own it or not. With nothing typed it lists
  every set to **Browse**: open one to see all its cards in collector-number order,
  with **All**, **Owned** or **Missing**.
- **Cards and Browse** show cards as a **List**, **Thumbnails** or a **Carousel** (the
  menu at the top right; each remembers its choice). In the carousel, swipe sideways
  (a quick flick spins through many cards), tap the middle card to turn it over, pinch or
  double-tap it to look closer full screen, and swipe up for its details: the cards either side fade away, the card moves up and its
  details and copies appear below; swipe the card down to come back. Browse's carousel starts at
  a set's first card, and after that at the card you were on.
- **Filters** on Cards: set, rarity, finish, condition and purchase; the card's type,
  the game's own filters (Magic's color, color identity and mana value; Pokémon's type
  and category) and language; tags; and price.
- **Charts and statistics:** Home's and each set's value chart has 30D, 90D, 1Y, All
  and **Custom** (choose the first and last day); touch and drag along it for a day's
  value and price paid. A card under Most valuable or Most copies opens its page; in
  Statistics a price band opens its cards, and touching a month's bar offers that
  month's cards.
- **Settings** (in More): Appearance (System, Light or Dark), pictures in lists, the
  value chart's starting range, how set completion counts, how often prices update
  (with **Refresh prices now**), and the condition and date new cards start with. These
  are the same settings as on the desktop, kept with the collection. About, at the end,
  says where card data comes from and that the app is unofficial.
- **A card's page** shows any card, owned or not: tap its picture to turn it over, pinch or double-tap it to look closer full screen
  (drag to move around; swipe down or ✕ to close), add
  copies, watch its price or put it on a list. Tapping a card on a list opens its page.

## Where your data lives

Your collection is kept in the **data folder**. Each game has its own folder in it:
`mtg/` holds `collection.json` (your cards), `price-history.json`, `lots.json`,
`sales.json` (sold cards), `lists.json` (lists and decks), `watchlist.json`,
`sealed.json` and `backups/`.

By default the data folder is the app's own folder:

| Platform | The app's folder |
|---|---|
| macOS | `~/Library/Application Support/io.github.jrhorner1.tcgbinder` |
| Windows | `%APPDATA%\io.github.jrhorner1.tcgbinder` |
| Linux | `~/.local/share/io.github.jrhorner1.tcgbinder` |
| iPhone, iPad | the app's private storage |

The app's folder always holds this device's `settings.json`, the log file
`tcgbinder.log` and caches.

**Settings → Data** shows where the data folder is, with **Show in Finder** (on
Windows **Show in Explorer**) to open it in your file browser. The desktop app has the
button, and so does the web app when it runs on the same computer as the browser (the
default); the iPhone app, and a web app reached from another device, don't.

### Choosing another folder

**Settings → Data → Change…** (desktop app) picks another data folder, for example
one in iCloud Drive, Dropbox or OneDrive, so two computers share one collection. The
web app has a box for the folder's path instead.
- An empty folder: **Move it here** takes your cards, price history and backups
  along (and deletes them from the old folder once the copies check out); **Start
  fresh** begins an empty collection there.
- A folder that already has a collection: **Use it** opens that collection. Yours
  stays where it was.

The desktop app then restarts to use the new folder; restart the web app yourself.
**Use the default folder** goes back to the app's folder. The first time you open
the app, Home offers the same choice.

If the chosen folder can't be found when the app starts (a drive that isn't
connected, or a folder not synced yet), the app says so instead of starting an
empty collection there.

When another device changes the collection, this one picks the change up within 15
seconds. If two devices save at the same moment, the sync service keeps the other
version as a separate file (such as "collection 2.json"), and Home says so:
**Merge it** adds its cards and copies to yours without counting any twice (a card
deleted on one device comes back); **Discard it** deletes that file. A backup is
taken before merging. The same goes for the lots, sales, lists, watchlist and sealed
files: merging adds the lots, sales, lists, watches or sealed items only the other
version has (on a list
both have, the cards only it has, keeping the larger number wanted; for a card both
watch, the one reset more recently). See the README for command-line options.
