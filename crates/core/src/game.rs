//! What a trading card game provides to the app. Each game lives in its own crate (Magic
//! in `tcgbinder-mtg`) and keeps its own data folder, so games never share files.

use std::collections::{BTreeMap, HashMap};
use std::path::Path;

use anyhow::Result;
use serde::Serialize;

use crate::collection::Breakdown;
use crate::collection::{Card, CatalogUpdate, ListLine, SetInfo};
use crate::scan::Reading;
use crate::sealed::SealedProduct;

/// Progress callbacks receive the work done so far and the total.
pub type Progress<'a> = &'a mut dyn FnMut(usize, usize);

/// A trading card game the app can manage.
pub trait Game: Send + Sync {
    /// A short stable identifier, used for the game's data folder (e.g. "mtg").
    fn id(&self) -> &'static str;
    /// The display name (e.g. "Magic: The Gathering").
    fn name(&self) -> &'static str;

    /// Prepares the game to use `dir`, its private data folder, for caches.
    fn open(&self, dir: &Path) -> Result<()>;

    // Catalog lookups. Returned cards carry catalog data only; ownership (copies) is
    // left for the caller.

    /// One page of catalog search results for a name and/or set; `next_page` is the
    /// previous page's token.
    fn search(&self, text: &str, set: &str, next_page: &str) -> Result<SearchPage>;
    /// One page of the cards whose rules text contains `text`, one result per card (its
    /// newest printing), by name. A game without rules text to search finds nothing.
    fn search_rules(&self, text: &str, next_page: &str) -> Result<SearchPage> {
        let _ = (text, next_page);
        Ok(SearchPage::default())
    }
    /// One catalog printing by its ID (a card's key), or None when there's no such
    /// printing. A game that can't look one up finds none.
    fn card(&self, id: &str) -> Result<Option<Card>> {
        let _ = id;
        Ok(None)
    }
    /// Placeholder text for the Add page's name and set fields.
    fn search_hints(&self) -> (&'static str, &'static str);
    /// Fresh prices (and rules text) for the printings with these IDs.
    fn refresh(&self, ids: &[String], progress: Progress) -> Result<HashMap<String, CatalogUpdate>>;
    /// Every set, keyed by uppercase set code.
    fn sets(&self) -> Result<HashMap<String, SetInfo>>;

    /// Reads another app's export (CSV) and matches it to catalog printings.
    fn import(&self, data: &[u8], progress: Progress) -> Result<(Vec<Card>, ImportReport)>;

    /// Card names starting like `text`, for suggestions while typing (none by default).
    fn autocomplete(&self, _text: &str) -> Result<Vec<String>> {
        Ok(Vec::new())
    }

    /// Every printing of the same card (e.g. for moving a card to a different set),
    /// newest first, in `language` (one of [`Game::languages`]'s codes; "" for the
    /// catalog's usual choice).
    fn printings(&self, c: &Card, language: &str) -> Result<Vec<Card>>;
    /// Every card in a set (by uppercase code), in collector-number order.
    fn set_cards(&self, code: &str) -> Result<Vec<Card>>;

    // Presentation.

    /// The finish IDs as stored, e.g. "nonfoil", the usual one first.
    fn finishes(&self) -> &'static [&'static str];
    /// A finish's display name, e.g. "Normal".
    fn finish_name(&self, finish: &str) -> String;
    /// Whether the game calls a card a basic land (a bundle's lands may cost nothing).
    fn is_basic_land(&self, _c: &Card) -> bool {
        false
    }
    /// Reads a pasted card list, one card per line, without looking anything up (for
    /// matching it to cards already owned). None by default.
    fn parse_list(&self, _text: &str) -> Vec<ListLine> {
        Vec::new()
    }
    /// The rarity filter options, lowest first.
    fn rarities(&self) -> &'static [&'static str];
    /// The languages cards are printed in: code (as stored in `Card::language`) and
    /// name, the usual one first.
    fn languages(&self) -> &'static [(&'static str, &'static str)] {
        &[]
    }
    /// Extra filters shown with set, rarity and finish.
    fn filters(&self) -> Vec<Filter>;
    /// The game's own groupings on the Statistics page (e.g. Magic's colors).
    fn breakdowns(&self) -> Vec<Breakdown> {
        Vec::new()
    }
    /// Extra rows in the card editor.
    fn details(&self, c: &Card) -> Vec<Row>;
    /// The sealed products the catalog lists for a set (boxes, bundles, decks), for
    /// choosing one to add. None by default.
    fn sealed_products(&self, _set: &str) -> Result<Vec<SealedProduct>> {
        Ok(Vec::new())
    }
    /// The header of the catalog ID column in CSV exports, e.g. "Scryfall ID".
    fn catalog_id_label(&self) -> &'static str {
        "ID"
    }
    /// A link to the card on the catalog's website: (label, URL).
    fn card_link(&self, c: &Card) -> Option<(String, String)>;
    /// How the game's words read where cards are added: an example search, its sealed
    /// products' contents, its basic cards and a pasted list's example.
    fn add_words(&self) -> AddWords {
        AddWords::default()
    }
    /// The back of the game's cards, shown when a card is turned over. None by default.
    fn card_back(&self) -> CardBack {
        CardBack::None
    }

    /// The game's price history source, if it has one (Tools → Load price history).
    fn price_history(&self) -> Option<&dyn PriceHistorySource> {
        None
    }
    /// The game's card scanner, if it has one.
    fn scanner(&self) -> Option<&dyn Scanner> {
        None
    }
}

/// The game's words where cards are added (`GET /filters`'s `addWords`).
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AddWords {
    /// An example for the search box, e.g. "Shock, or Shock M19 for one set".
    pub search_example: &'static str,
    /// What the game calls the free basic cards in a bundle, e.g. "basic lands".
    pub basics: &'static str,
    /// Cards in a booster pack, the lot form's usual.
    pub cards_per_pack: u32,
    /// The lot form's buttons filling in a sealed product's contents.
    pub presets: &'static [LotPreset],
    /// An example of a pasted card list; "" when the game can't read one
    /// ([`Game::parse_list`] finds nothing), so pasting isn't offered.
    pub list_example: &'static str,
}

impl Default for AddWords {
    fn default() -> Self {
        AddWords { search_example: "", basics: "basic cards", cards_per_pack: 10, presets: &[], list_example: "" }
    }
}

/// A sealed product's usual contents: packs × cards per pack, other cards (a promo)
/// and free basic cards.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub struct LotPreset {
    pub label: &'static str,
    pub packs: u32,
    pub per: u32,
    pub extra: u32,
    pub basics: u32,
}

/// The back of a game's cards.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CardBack {
    /// The game has no picture of it.
    None,
    /// A picture on the web.
    Url(&'static str),
    /// A picture built into the app (the API serves it), and its media type.
    Image { bytes: &'static [u8], media_type: &'static str },
}

/// Daily prices by printing: catalog ID → finish → date → USD.
pub type DailyPriceMap = HashMap<String, HashMap<String, HashMap<String, f64>>>;

/// Implemented by games that can load daily price history.
pub trait PriceHistorySource: Send + Sync {
    /// Daily prices for the cards, reporting what it's doing through `status`.
    fn load(&self, cards: &[Card], status: &mut dyn FnMut(&str)) -> Result<DailyPriceMap>;
    /// Describes the source for the user, e.g. its size and window.
    fn info(&self) -> &'static str;
}

/// Implemented by games that can recognize a card from a photo: the text read off the
/// card (its name, set code, collector number, ...) is looked up in the catalog.
pub trait Scanner: Send + Sync {
    /// Summarizes what a reading says about the card, e.g. "shock|M19|156", and whether
    /// it says enough to look the card up. The camera captures once two readings in a
    /// row give the same complete key, so a blurry frame isn't used.
    fn scan_key(&self, r: &Reading) -> (String, bool);
    /// Looks up the card a reading describes.
    fn identify(&self, r: &Reading) -> Result<ScanResult>;
}

/// The outcome of identifying a scanned card.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ScanResult {
    /// What was read off the card, e.g. "Shock · M19 · 156".
    pub read: String,
    /// The card name read (or matched), for searching by hand.
    pub name: String,
    /// The printings it could be, best first. Empty if nothing matched.
    pub candidates: Vec<Card>,
    /// The first candidate is certainly the printing scanned (its set and collector
    /// number were read and agree with the name).
    pub exact: bool,
    /// Explains a partial match, e.g. that the set couldn't be read.
    pub note: String,
}

/// One page of catalog search results.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct SearchPage {
    pub cards: Vec<Card>,
    pub total: usize,
    /// An opaque token for the next page; "" on the last.
    pub next_page: String,
}

/// A summary of an import for the user.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ImportReport {
    /// The detected source app, e.g. "EchoMTG".
    pub format: String,
    /// The rows read from the file.
    pub rows: usize,
    /// Warnings about the file's columns first, then rows needing attention
    /// (approximate matches, not found).
    pub notes: Vec<String>,
    /// The rows that matched no card, as they appear in the file.
    pub unmatched: Vec<UnmatchedRow>,
    /// The file's header line, to put above the unmatched rows.
    pub header: String,
    /// The returned cards (by index) matched by name only, so any printing may be meant.
    pub approximate: Vec<usize>,
}

/// A line of an import file that matched no card.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct UnmatchedRow {
    /// The 1-based line in the file.
    pub line: u64,
    /// The line as it appears in the file.
    pub text: String,
}

/// A game-specific filter menu, e.g. Magic's colors.
pub struct Filter {
    /// Shown as the menu's placeholder.
    pub name: &'static str,
    /// The choices; the app adds "Any".
    pub options: &'static [&'static str],
    pub matches: fn(&Card, &str) -> bool,
}

/// A label/value line in the card editor.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "PascalCase")]
pub struct Row {
    pub label: String,
    pub value: String,
}

/// Display names for a game's finishes.
pub fn finish_names(g: &dyn Game) -> BTreeMap<String, String> {
    g.finishes().iter().map(|f| (f.to_string(), g.finish_name(f))).collect()
}
