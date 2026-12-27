//! The Pokémon Trading Card Game for TCG Binder, using TCGdex for the card catalog and
//! TCGplayer's prices (which TCGdex carries on each card). Pokémon TCG Pocket, the
//! digital game, is left out.

mod importer;
pub mod tcgdex;
#[cfg(any(test, feature = "testing"))]
pub mod testing;

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use anyhow::{Result, bail};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use tcgbinder_core::collection::{Breakdown, Card, CatalogUpdate, SetInfo};
use tcgbinder_core::dates;
use tcgbinder_core::game::{AddWords, CardBack, Filter, Game, ImportReport, LotPreset, Progress, Row, SearchPage};

/// The game's identifier and data folder name.
pub const ID: &str = "pokemon";

/// The finishes, as stored: the printings TCGdex lists for a card.
pub const NORMAL: &str = "normal";
pub const HOLO: &str = "holofoil";
pub const REVERSE: &str = "reverse-holofoil";
pub const FIRST_EDITION: &str = "1st-edition";

/// The energy types, as the Type filter offers them.
const TYPES: &[&str] = &["Grass", "Fire", "Water", "Lightning", "Psychic", "Fighting", "Darkness", "Metal", "Fairy", "Dragon", "Colorless"];
/// The card categories, as the Category filter offers them.
const CATEGORIES: &[&str] = &["Pokémon", "Trainer", "Energy"];

/// The rarities, roughly lowest first, in TCGdex's spelling (Pokémon TCG Pocket's left
/// out).
const RARITIES: &[&str] = &[
    "Common",
    "Uncommon",
    "Rare",
    "Rare Holo",
    "Holo Rare",
    "Rare Holo LV.X",
    "Rare PRIME",
    "LEGEND",
    "Holo Rare V",
    "Holo Rare VMAX",
    "Holo Rare VSTAR",
    "Double rare",
    "ACE SPEC Rare",
    "Radiant Rare",
    "Amazing Rare",
    "Shiny rare",
    "Shiny rare V",
    "Shiny rare VMAX",
    "Illustration rare",
    "Ultra Rare",
    "Full Art Trainer",
    "Shiny Ultra Rare",
    "Special illustration rare",
    "Secret Rare",
    "Hyper rare",
    "Mega Attack Rare",
    "Mega Hyper Rare",
    "Black White Rare",
    "Classic Collection",
    "Pikachu Rare",
    "Promo",
    "None",
];

/// How long the cached set list is used before it is downloaded again.
const SETS_MAX_AGE_DAYS: i64 = 7;
/// The most pages of 100 read for a set or a card's printings.
const MAX_PAGES: usize = 10;

/// The Pokémon TCG, using TCGdex.
pub struct Pokemon {
    pub tcgdex: tcgdex::Client,
    dir: Mutex<PathBuf>,
    /// The set list, once loaded.
    sets: Mutex<Option<Arc<Sets>>>,
    /// The cache for [`Game::set_cards`].
    set_cards: Mutex<HashMap<String, Vec<Card>>>,
}

impl Default for Pokemon {
    /// Pokémon using the live TCGdex.
    fn default() -> Self {
        Pokemon::with_client(tcgdex::Client::default())
    }
}

/// The sets, by TCGdex ID (Pocket's set aside).
#[derive(Default)]
struct Sets {
    by_id: HashMap<String, tcgdex::Set>,
    /// Pokémon TCG Pocket's sets, whose cards are left out.
    pocket: HashSet<String>,
}

impl Sets {
    /// The sets, leaving out those TCGdex has no cards in (Browse would open them empty).
    fn new(list: Vec<tcgdex::Set>) -> Sets {
        let mut s = Sets::default();
        for set in list {
            if set.has_cards == Some(false) {
                continue;
            }
            if set.serie.as_ref().is_some_and(|x| x.id == tcgdex::POCKET_SERIES) {
                s.pocket.insert(set.id);
            } else {
                s.by_id.insert(set.id.clone(), set);
            }
        }
        s
    }

    /// TCGdex's ID for a set code as the app keeps it (uppercase).
    fn id_for(&self, code: &str) -> Option<&str> {
        self.by_id.keys().find(|id| id.eq_ignore_ascii_case(code)).map(String::as_str)
    }
}

/// The cached set list's file.
#[derive(Default, Serialize, Deserialize)]
#[serde(default)]
struct SetsCache {
    /// `YYYY-MM-DD`.
    fetched: String,
    sets: Vec<tcgdex::Set>,
}

impl Pokemon {
    pub fn with_client(tcgdex: tcgdex::Client) -> Pokemon {
        Pokemon { tcgdex, dir: Mutex::default(), sets: Mutex::default(), set_cards: Mutex::default() }
    }

    /// The set list: kept for the session, cached on disk for a week (a stale cache is
    /// used when TCGdex can't be reached). With neither, an empty list: cards still
    /// work, without release dates.
    fn sets_list(&self) -> Arc<Sets> {
        if let Some(s) = self.sets.lock().unwrap().clone() {
            return s;
        }
        let path = self.dir.lock().unwrap().join("tcgdex-sets.json");
        let cache: SetsCache = std::fs::read(&path).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        // A list saved before sets said whether they have cards is fetched again.
        let fresh_enough = dates::parse(&cache.fetched).is_some_and(|d| (dates::today() - d).num_days() < SETS_MAX_AGE_DAYS)
            && cache.sets.iter().any(|s| s.has_cards.is_some());
        let list = if !cache.sets.is_empty() && fresh_enough {
            cache.sets
        } else {
            match self.tcgdex.sets() {
                Ok(fresh) => {
                    let file = SetsCache { fetched: dates::today_string(), sets: fresh };
                    if let Ok(b) = serde_json::to_vec(&file) {
                        let _ = std::fs::write(&path, b);
                    }
                    file.sets
                }
                Err(e) => {
                    tracing::warn!(error = %e, "could not load the Pokémon set list");
                    if cache.sets.is_empty() {
                        return Arc::new(Sets::default()); // try again next time
                    }
                    cache.sets
                }
            }
        };
        let sets = Arc::new(Sets::new(list));
        *self.sets.lock().unwrap() = Some(sets.clone());
        sets
    }

    /// The cards of every page matching a name and an ID, up to [`MAX_PAGES`], as
    /// collection cards, Pocket's left out.
    fn find_all(&self, name: &str, id: &str) -> Result<Vec<Card>> {
        let sets = self.sets_list();
        let mut out = Vec::new();
        for page in 1..=MAX_PAGES {
            let found = self.tcgdex.find_cards(name, id, page)?;
            let last = found.len() < tcgdex::PAGE_SIZE;
            out.extend(found.iter().filter(|c| !sets.pocket.contains(&c.set.id)).map(|c| from_tcgdex(c, &sets)));
            if last {
                break;
            }
        }
        Ok(out)
    }
}

/// Copies a TCGdex card into a collection card. Pokémon-only fields go into its attrs.
fn from_tcgdex(c: &tcgdex::Card, sets: &Sets) -> Card {
    let set = sets.by_id.get(&c.set.id);
    let market = c.pricing.as_ref().map(market_from_pricing).unwrap_or_default();
    let mut finishes = finishes_of(c.variants.as_ref());
    for f in market.keys() {
        if !finishes.contains(f) {
            finishes.push(f.clone());
        }
    }
    if finishes.is_empty() {
        finishes.push(NORMAL.into());
    }
    sort_finishes(&mut finishes);
    let mut card = Card {
        id: c.id.clone(),
        name: c.name.clone(),
        set: c.set.id.to_uppercase(),
        set_name: set.map_or_else(|| c.set.name.clone(), |s| s.name.clone()),
        collector_number: c.local_id.clone(),
        rarity: c.rarity.clone().filter(|r| r != "None").unwrap_or_default(),
        released_at: set.and_then(|s| s.release_date.clone()).unwrap_or_default(),
        image_uri: c.image.as_ref().map(|i| format!("{i}/high.webp")).unwrap_or_default(),
        type_line: type_line(c),
        rules_text: rules_text(c),
        language: "en".into(),
        finishes,
        prices_updated: if c.pricing.is_some() { dates::today_string() } else { String::new() },
        market,
        ..Card::default()
    };
    let text = |s: &Option<String>| s.as_deref().filter(|s| !s.is_empty()).map_or(Value::Null, Value::from);
    card.set_attr("category", text(&c.category));
    card.set_attr("hp", c.hp.map_or(Value::Null, Value::from));
    card.set_attr("types", c.types.clone().filter(|t| !t.is_empty()).map_or(Value::Null, Value::from));
    card.set_attr("stage", text(&c.stage));
    card.set_attr("regulation_mark", text(&c.regulation_mark));
    card.set_attr("illustrator", text(&c.illustrator));
    card.set_attr("tcgplayer_id", c.pricing.as_ref().and_then(tcgdex::Pricing::tcgplayer_id).map_or(Value::Null, Value::from));
    card
}

/// Puts finishes in the app's order.
fn sort_finishes(finishes: &mut [String]) {
    finishes.sort_by_key(|f| [NORMAL, HOLO, REVERSE, FIRST_EDITION].iter().position(|x| x == f));
}

/// The finishes a card's printings come in.
fn finishes_of(v: Option<&tcgdex::Variants>) -> Vec<String> {
    let Some(v) = v else { return Vec::new() };
    [(v.normal, NORMAL), (v.holo, HOLO), (v.reverse, REVERSE), (v.first_edition, FIRST_EDITION)]
        .into_iter()
        .filter(|(has, _)| *has)
        .map(|(_, f)| f.to_string())
        .collect()
}

/// TCGplayer's USD prices as a price per finish. TCGplayer names the printings its own
/// way; ones the app has no finish for are left out.
fn market_from_pricing(p: &tcgdex::Pricing) -> BTreeMap<String, f64> {
    let mut out = BTreeMap::new();
    for (printing, price) in p.tcgplayer_usd() {
        let finish = match printing.as_str() {
            "normal" | "unlimited" | "unlimitedNormal" => NORMAL,
            "holofoil" | "unlimitedHolofoil" => HOLO,
            "reverse-holofoil" | "reverseHolofoil" => REVERSE,
            "1stEdition" | "1stEditionNormal" | "1stEditionHolofoil" => FIRST_EDITION,
            _ => continue,
        };
        // TCGplayer's own name wins over an "unlimited" one for the same finish.
        if !printing.starts_with("unlimited") || !out.contains_key(finish) {
            out.insert(finish.to_string(), price);
        }
    }
    out
}

/// What kind of card it is: "Pokémon — Stage 2 · Fire", "Trainer — Supporter",
/// "Energy — Basic".
fn type_line(c: &tcgdex::Card) -> String {
    let words = |s: &str| {
        // "Stage2" → "Stage 2"
        let mut out = String::new();
        for (i, ch) in s.chars().enumerate() {
            if i > 0 && ch.is_ascii_digit() && !out.ends_with(|p: char| p.is_ascii_digit() || p == ' ') {
                out.push(' ');
            }
            out.push(ch);
        }
        out
    };
    match c.category.as_deref() {
        Some("Pokemon") => {
            let mut parts: Vec<String> = c.stage.iter().map(|s| words(s)).collect();
            if let Some(t) = &c.types {
                parts.push(t.join("/"));
            }
            if parts.is_empty() { "Pokémon".into() } else { format!("Pokémon — {}", parts.join(" · ")) }
        }
        Some("Trainer") => c.trainer_type.as_ref().map_or_else(|| "Trainer".into(), |t| format!("Trainer — {t}")),
        Some("Energy") => {
            let kind = c.energy_type.as_deref().map(|t| if t == "Normal" { "Basic" } else { t });
            kind.map_or_else(|| "Energy".into(), |t| format!("Energy — {t}"))
        }
        Some(other) => other.to_string(),
        None => String::new(),
    }
}

/// The card's text: its abilities, attacks (cost, name, damage, effect) and a
/// Trainer's or Energy's effect, a line each.
fn rules_text(c: &tcgdex::Card) -> String {
    let mut lines = Vec::new();
    for a in c.abilities.iter().flatten() {
        let kind = a.kind.as_deref().unwrap_or("Ability");
        lines.push(format!("{kind}: {} — {}", a.name, a.effect.as_deref().unwrap_or("")).trim_end_matches([' ', '—']).to_string());
    }
    for a in c.attacks.iter().flatten() {
        let mut line = String::new();
        if let Some(cost) = a.cost.as_ref().filter(|c| !c.is_empty()) {
            line.push_str(&format!("[{}] ", cost.join(" ")));
        }
        line.push_str(&a.name);
        match &a.damage {
            Some(Value::String(d)) if !d.is_empty() => line.push_str(&format!(" {d}")),
            Some(Value::Number(n)) => line.push_str(&format!(" {n}")),
            _ => {}
        }
        if let Some(e) = a.effect.as_deref().filter(|e| !e.is_empty()) {
            line.push_str(&format!(": {e}"));
        }
        lines.push(line);
    }
    if let Some(e) = c.effect.as_deref().filter(|e| !e.is_empty()) {
        lines.push(e.to_string());
    }
    lines.join("\n")
}

/// Orders collector numbers as a binder does: by their number ("2" before "10"),
/// then as text ("TG01" after the numbered cards).
fn number_order(n: &str) -> (u64, String) {
    let digits: String = n.chars().take_while(char::is_ascii_digit).collect();
    (digits.parse().unwrap_or(u64::MAX), n.to_string())
}

impl Game for Pokemon {
    fn id(&self) -> &'static str {
        ID
    }

    fn name(&self) -> &'static str {
        "Pokémon"
    }

    fn open(&self, dir: &Path) -> Result<()> {
        *self.dir.lock().unwrap() = dir.to_path_buf();
        *self.sets.lock().unwrap() = None;
        Ok(())
    }

    /// Cards whose name contains the text, in a set if one is given, newest set first
    /// within each page of 100.
    fn search(&self, text: &str, set: &str, next_page: &str) -> Result<SearchPage> {
        let (text, set) = (text.trim(), set.trim());
        if text.is_empty() && set.is_empty() {
            return Ok(SearchPage::default());
        }
        let sets = self.sets_list();
        let id_filter = match set {
            "" => String::new(),
            code => match sets.id_for(code) {
                Some(id) => format!("{id}-"),
                None => return Ok(SearchPage::default()), // no such set
            },
        };
        let page = next_page.parse::<usize>().unwrap_or(1).max(1);
        let found = self.tcgdex.find_cards(text, &id_filter, page)?;
        let more = found.len() >= tcgdex::PAGE_SIZE;
        let mut cards: Vec<Card> = found
            .iter()
            .filter(|c| !sets.pocket.contains(&c.set.id) && (id_filter.is_empty() || c.id.starts_with(&id_filter)))
            .map(|c| from_tcgdex(c, &sets))
            .collect();
        cards.sort_by(|a, b| b.released_at.cmp(&a.released_at));
        let total = (page - 1) * tcgdex::PAGE_SIZE + cards.len() + if more { 1 } else { 0 };
        Ok(SearchPage { cards, total, next_page: if more { (page + 1).to_string() } else { String::new() } })
    }

    /// A card by its TCGdex ID, with its prices.
    fn card(&self, id: &str) -> Result<Option<Card>> {
        if id.is_empty() {
            return Ok(None);
        }
        let sets = self.sets_list();
        Ok(self.tcgdex.card(id)?.filter(|c| !sets.pocket.contains(&c.set.id)).map(|c| from_tcgdex(&c, &sets)))
    }

    fn search_hints(&self) -> (&'static str, &'static str) {
        ("Card name, e.g. Charizard ex", "Set, e.g. SV03.5")
    }

    /// TCGdex has prices only on each card's own page, so this asks for each card in
    /// turn (paced; a few minutes for a couple of thousand cards).
    fn refresh(&self, ids: &[String], progress: Progress) -> Result<HashMap<String, CatalogUpdate>> {
        let sets = self.sets_list();
        let mut out = HashMap::new();
        for (n, id) in ids.iter().enumerate() {
            if let Some(c) = self.tcgdex.card(id)? {
                let card = from_tcgdex(&c, &sets);
                let update = CatalogUpdate {
                    market: card.market,
                    type_line: card.type_line,
                    rules_text: card.rules_text,
                    price_from: String::new(),
                };
                out.insert(c.id, update);
            }
            progress(n + 1, ids.len());
        }
        Ok(out)
    }

    /// TCGdex's sets (Pocket's left out), keyed by uppercase ID.
    fn sets(&self) -> Result<HashMap<String, SetInfo>> {
        let sets = self.sets_list();
        if sets.by_id.is_empty() {
            bail!("the Pokémon set list couldn't be loaded from TCGdex");
        }
        Ok(sets
            .by_id
            .values()
            .map(|s| {
                let code = s.id.to_uppercase();
                let info = SetInfo {
                    code: code.clone(),
                    name: s.name.clone(),
                    card_count: s.card_count.total,
                    released_at: s.release_date.clone().unwrap_or_default(),
                    printed_size: s.card_count.official,
                };
                (code, info)
            })
            .collect())
    }

    /// Reads another app's CSV export and matches its rows to TCGdex's cards, a set at a
    /// time. The cards carry no prices: they're priced once they're saved.
    fn import(&self, data: &[u8], progress: Progress) -> Result<(Vec<Card>, ImportReport)> {
        importer::import(self, data, progress)
    }

    /// Every printing with exactly the card's name, newest first.
    fn printings(&self, c: &Card, _language: &str) -> Result<Vec<Card>> {
        let mut out = self.find_all(&format!("eq:{}", c.name), "")?;
        out.retain(|p| p.name.eq_ignore_ascii_case(&c.name));
        out.sort_by(|a, b| b.released_at.cmp(&a.released_at));
        Ok(out)
    }

    /// A set's cards, cached for the session (sets rarely change).
    fn set_cards(&self, code: &str) -> Result<Vec<Card>> {
        let code = code.trim().to_uppercase();
        if let Some(cached) = self.set_cards.lock().unwrap().get(&code) {
            return Ok(cached.clone());
        }
        let Some(id) = self.sets_list().id_for(&code).map(str::to_string) else { return Ok(Vec::new()) };
        let prefix = format!("{id}-");
        let mut found = self.find_all("", &prefix)?;
        found.retain(|c| c.id.starts_with(&prefix));
        found.sort_by_cached_key(|c| number_order(&c.collector_number));
        self.set_cards.lock().unwrap().insert(code, found.clone());
        Ok(found)
    }

    fn finishes(&self) -> &'static [&'static str] {
        &[NORMAL, HOLO, REVERSE, FIRST_EDITION]
    }

    fn finish_name(&self, f: &str) -> String {
        match f {
            NORMAL => "Normal".into(),
            HOLO => "Holo".into(),
            REVERSE => "Reverse Holo".into(),
            FIRST_EDITION => "1st Edition".into(),
            other => other.to_string(),
        }
    }

    fn rarities(&self) -> &'static [&'static str] {
        RARITIES
    }

    fn languages(&self) -> &'static [(&'static str, &'static str)] {
        &[("en", "English")]
    }

    fn filters(&self) -> Vec<Filter> {
        vec![
            Filter { name: "Type", options: TYPES, matches: matches_type },
            Filter { name: "Category", options: CATEGORIES, matches: matches_category },
        ]
    }

    fn breakdowns(&self) -> Vec<Breakdown> {
        vec![
            Breakdown { name: "Type", param: Some("f.Type"), order: TYPES, labels: type_labels },
            Breakdown { name: "Category", param: Some("f.Category"), order: CATEGORIES, labels: category_labels },
        ]
    }

    fn details(&self, c: &Card) -> Vec<Row> {
        let row = |label: &str, value: String| (!value.is_empty()).then(|| Row { label: label.into(), value });
        let hp = c.attrs.get("hp").and_then(Value::as_i64).map(|n| n.to_string()).unwrap_or_default();
        [
            row("HP", hp),
            row("Type", c.attr_strings("types").join(", ")),
            row("Regulation mark", c.attr_str("regulation_mark").to_string()),
            row("Illustrator", c.attr_str("illustrator").to_string()),
        ]
        .into_iter()
        .flatten()
        .collect()
    }

    fn catalog_id_label(&self) -> &'static str {
        "TCGdex ID"
    }

    /// TCGdex has no page of its own for a card.
    fn card_link(&self, _c: &Card) -> Option<(String, String)> {
        None
    }

    /// Basic Energy comes free in an Elite Trainer Box, as basic lands do in Magic.
    fn is_basic_land(&self, c: &Card) -> bool {
        c.type_line == "Energy — Basic"
    }

    /// Pasted lists aren't read yet, so there's no example (and no pasting).
    fn add_words(&self) -> AddWords {
        AddWords {
            search_example: "Charizard ex",
            basics: "basic Energy",
            cards_per_pack: 10,
            presets: &[
                LotPreset { label: "Booster pack", packs: 1, per: 10, extra: 0, basics: 0 },
                LotPreset { label: "Booster bundle", packs: 6, per: 10, extra: 0, basics: 0 },
                LotPreset { label: "Booster box", packs: 36, per: 10, extra: 0, basics: 0 },
                LotPreset { label: "Elite Trainer Box", packs: 9, per: 10, extra: 1, basics: 45 },
            ],
            list_example: "",
        }
    }

    /// The back every English Pokémon card shares, built into the app.
    fn card_back(&self) -> CardBack {
        CardBack::Image { bytes: include_bytes!("../assets/card-back.webp"), media_type: "image/webp" }
    }
}

/// A card's category as the filters name it ("Pokémon", with its accent).
fn category_of(c: &Card) -> &str {
    match c.attr_str("category") {
        "Pokemon" => "Pokémon",
        other => other,
    }
}

fn matches_type(c: &Card, want: &str) -> bool {
    c.attr_strings("types").iter().any(|t| t.eq_ignore_ascii_case(want))
}

fn matches_category(c: &Card, want: &str) -> bool {
    category_of(c).eq_ignore_ascii_case(want)
}

fn type_labels(c: &Card) -> Vec<String> {
    c.attr_strings("types").iter().map(|t| t.to_string()).collect()
}

fn category_labels(c: &Card) -> Vec<String> {
    match category_of(c) {
        "" => Vec::new(),
        cat => vec![cat.to_string()],
    }
}

#[cfg(test)]
mod tests;
