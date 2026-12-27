//! Matching a row to its TCGdex card: by its ID, then by number and name in the set the
//! file names, then by name alone when only one card can be meant.

use std::collections::HashMap;
use std::sync::Arc;

use anyhow::{Result, bail};
use tcgbinder_core::collection::Card;
use tcgbinder_core::csv_import::normalize_name;
use tcgbinder_core::game::Game;

use super::formats::Row;
use crate::{Pokemon, Sets, tcgdex};

/// What a row matched.
pub enum Match {
    Found {
        card: Box<Card>,
        /// The set and number didn't both agree, so another printing may be meant.
        by_name_only: bool,
    },
    /// Why nothing did.
    Missing(&'static str),
}

/// Matches rows, asking TCGdex for each set (and each name) once.
pub struct Resolver<'a> {
    game: &'a Pokemon,
    sets: Arc<Sets>,
    by_name: HashMap<String, Vec<Card>>,
}

impl<'a> Resolver<'a> {
    pub fn new(game: &'a Pokemon) -> Result<Resolver<'a>> {
        let sets = game.sets_list();
        if sets.by_id.is_empty() {
            bail!("the Pokémon set list couldn't be loaded from TCGdex, so the cards can't be matched; try again later");
        }
        Ok(Resolver { game, sets, by_name: HashMap::new() })
    }

    pub fn resolve(&mut self, row: &Row) -> Result<Match> {
        if !matches!(row.language.trim().to_lowercase().as_str(), "" | "en" | "eng" | "english") {
            return Ok(Match::Missing("only English cards can be imported"));
        }
        let agrees = |c: &Card| names_match(&row.name, &c.name);
        let exact = |c: &Card| Ok(Match::Found { card: Box::new(c.clone()), by_name_only: false });
        let approximate = |c: &Card| Ok(Match::Found { card: Box::new(c.clone()), by_name_only: true });

        // This app's own CSV has the ID, whose set is loaded once for all its cards.
        if let Some((set, _)) = row.tcgdex_id.rsplit_once('-') {
            let cards = self.game.set_cards(set)?;
            if let Some(c) = cards.iter().find(|c| c.id.eq_ignore_ascii_case(&row.tcgdex_id) && agrees(c)) {
                return exact(c);
            }
        }
        if row.name.is_empty() {
            return Ok(Match::Missing("no card has this ID"));
        }

        let number = Number::parse(&row.number);
        let set_ids = find_sets(&self.sets, &row.sets);
        let mut in_sets = Vec::new();
        for id in &set_ids {
            let cards = self.game.set_cards(id)?;
            in_sets.extend(cards.into_iter().filter(agrees));
        }
        if let Some(n) = &number {
            if let Some(c) = in_sets.iter().find(|c| Number::parse(&c.collector_number).as_ref() == Some(n)) {
                return exact(c);
            }
            // "261" for a promo numbered "SWSH261", or the other way round.
            if let Some(c) = only(in_sets.iter().filter(|c| Number::parse(&c.collector_number).is_some_and(|m| m.digits == n.digits))) {
                return exact(c);
            }
        }
        if let Some(c) = only(in_sets.iter()) {
            return approximate(c);
        }
        if !in_sets.is_empty() {
            return Ok(Match::Missing("the set has several cards with this name, and none with this number"));
        }

        // The set isn't one TCGdex knows by this name, or doesn't have the card.
        let named = self.named(&row.name)?;
        if named.is_empty() {
            return Ok(Match::Missing("no card with this name"));
        }
        if let Some(n) = &number {
            let numbered: Vec<&Card> = named.iter().filter(|c| Number::parse(&c.collector_number).as_ref() == Some(n)).collect();
            // The size printed after the number ("006/165") tells the sets apart.
            let size = row.number.split_once('/').and_then(|(_, s)| s.trim().parse::<usize>().ok());
            let sized = |c: &&&Card| size.is_some() && self.sets.id_for(&c.set).map(|id| self.sets.by_id[id].card_count.official) == size;
            if let Some(c) = only(numbered.iter().filter(sized)) {
                return if row.sets.is_empty() { exact(c) } else { approximate(c) };
            }
            if let Some(c) = only(numbered.iter()) {
                return approximate(c);
            }
        } else if row.sets.is_empty()
            && let Some(c) = only(named.iter())
        {
            return approximate(c);
        }
        Ok(Match::Missing(if set_ids.is_empty() && !row.sets.is_empty() {
            "the set wasn't recognised, and the card's name and number don't settle which printing it is"
        } else if number.is_some() {
            "no card with this name has this number in the set"
        } else {
            "several cards have this name; a set and number are needed"
        }))
    }

    /// The cards of every set with this name.
    fn named(&mut self, name: &str) -> Result<Vec<Card>> {
        let name = strip_notes(name);
        if normalize_name(name).is_empty() {
            return Ok(Vec::new());
        }
        if let Some(found) = self.by_name.get(name) {
            return Ok(found.clone());
        }
        let mut found = self.game.find_all(name, "")?;
        found.retain(|c| names_match(name, &c.name));
        self.by_name.insert(name.to_string(), found.clone());
        Ok(found)
    }
}

/// The item, if there is exactly one.
fn only<T>(mut items: impl Iterator<Item = T>) -> Option<T> {
    let first = items.next()?;
    items.next().is_none().then_some(first)
}

/// A collector number for comparing: "006/165", "6" and "006" are the same, and so are
/// "TG01/TG30" and "TG1".
#[derive(Clone, Debug, PartialEq, Eq)]
struct Number {
    /// Uppercase, e.g. "TG".
    prefix: String,
    digits: u32,
    /// Uppercase, e.g. the "A" of "177a".
    suffix: String,
}

impl Number {
    fn parse(raw: &str) -> Option<Number> {
        let n: String = raw.split('/').next()?.chars().filter(|c| c.is_alphanumeric()).collect::<String>().to_uppercase();
        let start = n.find(|c: char| c.is_ascii_digit())?;
        let end = n[start..].find(|c: char| !c.is_ascii_digit()).map_or(n.len(), |i| start + i);
        Some(Number { prefix: n[..start].into(), digits: n[start..end].parse().ok()?, suffix: n[end..].into() })
    }
}

/// A name without the notes some apps add in brackets: "Pikachu (Full Art)".
fn strip_notes(name: &str) -> &str {
    let mut name = name.trim();
    while name.ends_with([')', ']']) {
        match name.rfind(['(', '[']) {
            Some(i) if i > 0 => name = name[..i].trim(),
            _ => break,
        }
    }
    name
}

/// Whether a file's name for a card is TCGdex's, ignoring case, accents, punctuation and
/// notes in brackets. No name (a file with only IDs) agrees with any.
fn names_match(file: &str, card: &str) -> bool {
    let key = |s: &str| {
        let mut s = strip_notes(s).replace('&', " and ");
        // Other apps spell out TCGdex's symbols, but leave out the δ.
        for (symbol, word) in [("♂", " M"), ("♀", " F"), ("☆", " Star"), ("★", " Star"), ("δ", "")] {
            s = s.replace(symbol, word);
        }
        let n = normalize_name(&s);
        // "Basic Fire Energy" is TCGdex's "Fire Energy".
        n.strip_prefix("basic").filter(|r| r.ends_with("energy")).map(str::to_string).unwrap_or(n)
    };
    file.is_empty() || key(file) == key(card)
}

/// TCGdex's sets for what a file says of a card's set (codes and names), the likeliest
/// first.
fn find_sets(sets: &Sets, texts: &[String]) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for text in texts {
        for id in sets_named(sets, text) {
            if !out.contains(&id) {
                out.push(id);
            }
        }
    }
    out
}

/// A set's name for comparing.
fn set_key(s: &str) -> String {
    normalize_name(&s.replace('&', " and "))
}

/// A set ID for comparing: "SV03", "sv3" and "sv03" are the same, "sv03.5" isn't.
fn id_key(s: &str) -> String {
    let s = s.trim().to_lowercase();
    let at = s.find(|c: char| c.is_ascii_digit()).unwrap_or(s.len());
    format!("{}{}", &s[..at], s[at..].trim_start_matches('0'))
}

/// Other apps' names (as [`set_key`] leaves them) that no rule turns into TCGdex's, with
/// TCGdex's ID.
const OTHER_NAMES: &[(&str, &str)] = &[
    ("smbaseset", "sm1"),
    ("wotcpromo", "basep"),
    ("wotcpromos", "basep"),
    ("wizardspromos", "basep"),
    ("nintendopromos", "np"),
    ("nintendopromo", "np"),
];

/// The sets one text may mean: an ID, or a name as TCGdex or TCGplayer ("SV03: Obsidian
/// Flames", "XY - Evolutions", "SV: Scarlet & Violet 151") write it.
fn sets_named(sets: &Sets, text: &str) -> Vec<String> {
    let matching = |f: &dyn Fn(&tcgdex::Set) -> bool| {
        let mut ids: Vec<String> = sets.by_id.values().filter(|s| f(s)).map(|s| s.id.clone()).collect();
        ids.sort();
        ids
    };
    let by_id = |code: &str| matching(&|s| id_key(&s.id) == id_key(code));
    let series = |s: &tcgdex::Set| s.serie.as_ref().map(|x| set_key(&x.name)).unwrap_or_default();

    let found = matching(&|s| set_key(&s.name) == set_key(text));
    if !found.is_empty() {
        return found;
    }
    let found = by_id(text);
    if !found.is_empty() {
        return found;
    }
    let (code, name) = text.split_once(':').or_else(|| text.split_once(" - ")).unwrap_or(("", text));
    let key = set_key(strip_notes(name));
    if key.is_empty() {
        return Vec::new();
    }
    if let Some((_, id)) = OTHER_NAMES.iter().find(|(n, _)| *n == key) {
        return by_id(id);
    }
    if key.contains("mcdonald") {
        // "McDonald's Promos 2022" is TCGdex's "McDonald's Collection 2022".
        let year: String = key.chars().filter(char::is_ascii_digit).collect();
        return matching(&|s| !year.is_empty() && set_key(&s.name).contains("mcdonald") && s.name.ends_with(&year));
    }
    if key.contains("promo") {
        // "SWSH: Sword & Shield Promo Cards" is TCGdex's "SWSH Black Star Promos", the
        // series' promo set, and so is "SM Promos".
        let short = if code.is_empty() { text.split_whitespace().next().unwrap_or("") } else { code.trim() }.to_lowercase();
        return matching(&|s| {
            let of_series = !series(s).is_empty() && key.contains(&series(s));
            set_key(&s.name).contains("promo") && (of_series || !short.is_empty() && s.id == format!("{short}p"))
        });
    }
    // The name, with or without its series (or "Pokémon") before it or "Base Set" after it.
    let plain = key.strip_suffix("baseset").filter(|k| !k.is_empty()).unwrap_or(&key);
    let mut found = matching(&|s| {
        let name = set_key(&s.name);
        name == key
            || name == plain
            || name == format!("{key}baseset")
            || key == format!("{}{name}", series(s))
            || key == format!("pokemon{name}")
    });
    // What's before the name can be TCGdex's ID, or the set TCGdex keeps a subset in
    // ("Generations: Radiant Collection").
    let parent = set_key(code);
    let parents = matching(&|s| !parent.is_empty() && set_key(&s.name) == parent);
    for id in by_id(code).into_iter().chain(parents) {
        if !found.contains(&id) {
            found.push(id);
        }
    }
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    fn set(id: &str, name: &str, series: &str) -> tcgdex::Set {
        let serie = Some(tcgdex::Serie { id: String::new(), name: series.into() });
        tcgdex::Set { id: id.into(), name: name.into(), serie, ..Default::default() }
    }

    #[test]
    fn set_names_from_other_apps() {
        let sets = Sets::new(vec![
            set("base1", "Base Set", "Base"),
            set("sv01", "Scarlet & Violet", "Scarlet & Violet"),
            set("sv03", "Obsidian Flames", "Scarlet & Violet"),
            set("sv03.5", "151", "Scarlet & Violet"),
            set("svp", "SVP Black Star Promos", "Scarlet & Violet"),
            set("swsh12", "Silver Tempest", "Sword & Shield"),
            set("g1", "Generations", "XY"),
            set("ecard1", "Expedition Base Set", "E-Card"),
            set("cel25cc", "Celebrations Classic Collection", "Sword & Shield"),
            set("sm1", "Sun & Moon", "Sun & Moon"),
            set("smp", "SM Black Star Promos", "Sun & Moon"),
            set("basep", "Wizards Black Star Promos", "Base"),
            set("2022swsh", "McDonald's Collection 2022", "McDonald's Collection"),
            set("2023sv", "McDonald's Collection 2023", "McDonald's Collection"),
            set("swshp", "SWSH Black Star Promos", "Sword & Shield"),
            set("xy12", "Evolutions", "XY"),
        ]);
        for (text, want) in [
            ("sv03.5", "sv03.5"),
            ("SV3", "sv03"),
            ("Obsidian Flames", "sv03"),
            ("SV03: Obsidian Flames", "sv03"),
            ("SV: Scarlet & Violet 151", "sv03.5"),
            ("Scarlet and Violet 151", "sv03.5"),
            ("SV01: Scarlet & Violet Base Set", "sv01"),
            ("XY - Evolutions", "xy12"),
            ("Base Set", "base1"),
            ("Base Set (Shadowless)", "base1"),
            ("SWSH12: Silver Tempest Trainer Gallery", "swsh12"),
            ("SWSH: Sword & Shield Promo Cards", "swshp"),
            ("Sword & Shield Promo", "swshp"),
            ("SV: Scarlet & Violet Promo Cards", "svp"),
            ("McDonald's Promos 2022", "2022swsh"),
            ("SM Promos", "smp"),
            ("WoTC Promo", "basep"),
            ("SM Base Set", "sm1"),
            ("Expedition", "ecard1"),
            ("Pokemon 151", "sv03.5"),
            ("Generations: Radiant Collection", "g1"),
            ("Celebrations: Classic Collection", "cel25cc"),
        ] {
            assert_eq!(sets_named(&sets, text), [want], "{text}");
        }
        assert!(sets_named(&sets, "Core Set 2019").is_empty());
        assert!(sets_named(&sets, "").is_empty());
    }

    #[test]
    fn numbers_and_names() {
        let same = |a, b| Number::parse(a).is_some() && Number::parse(a) == Number::parse(b);
        assert!(same("006/165", "6") && same("TG01/TG30", "tg1") && same("SWSH261", "SWSH261"));
        assert!(!same("177a", "177") && !same("TG12", "12"));
        assert!(Number::parse("").is_none() && Number::parse("promo").is_none());

        assert!(names_match("Pikachu (Full Art)", "Pikachu"));
        assert!(names_match("Flabebe", "Flabébé"));
        assert!(names_match("Gengar & Mimikyu GX", "Gengar & Mimikyu-GX"));
        assert!(names_match("Basic Fire Energy", "Fire Energy"));
        assert!(names_match("Professor's Research (Professor Oak)", "Professor’s Research"));
        assert!(names_match("Nidoran M", "Nidoran♂") && names_match("Nidoran ♀", "Nidoran♀") && !names_match("Nidoran F", "Nidoran♂"));
        assert!(names_match("Mudkip Star", "Mudkip ☆") && names_match("Metagross (Delta Species)", "Metagross δ"));
        assert!(names_match("", "Pikachu"));
        assert!(!names_match("Charizard", "Charizard ex") && !names_match("Charizard", "Dark Charizard"));
    }
}
