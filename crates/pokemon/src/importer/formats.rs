//! Reading a CSV export: recognising the app from its header, mapping its columns to a
//! `Row`, and cleaning each value.

use std::collections::{HashMap, HashSet};

use anyhow::{Result, bail};

use tcgbinder_core::Condition;
use tcgbinder_core::collection::{clean_user_tag, normalize_tags};
use tcgbinder_core::csv_import::{
    CsvFile, Misses, normalize_name, parse_date, parse_int_loose, read_csv, read_tags, skipped_tags_warning, try_price,
};

use crate::{FIRST_EDITION, HOLO, NORMAL, REVERSE};

/// One row of an export, not yet matched to a card.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Row {
    /// The 1-based line in the file.
    pub line: u64,
    pub name: String,
    /// What the file says of the set, most precise first: codes and names.
    pub sets: Vec<String>,
    /// The collector number as written, e.g. "006/165".
    pub number: String,
    pub tcgdex_id: String,
    pub quantity: i64,
    /// One of the app's finishes; `None` when the file doesn't say.
    pub finish: Option<&'static str>,
    pub condition: Condition,
    /// As written, e.g. "Japanese"; "" when the file doesn't say.
    pub language: String,
    pub price_paid: f64,
    /// `YYYY-MM-DD`, or "".
    pub acquired_date: String,
    pub tags: Vec<String>,
    /// The row as it appears in the file, so unmatched rows can be handed back.
    pub text: String,
}

impl Row {
    /// A short label for reports, e.g. "Line 12: Charizard ex (151 · 006/165)".
    pub fn describe(&self) -> String {
        let mut place: Vec<&str> = self.sets.last().map(String::as_str).into_iter().collect();
        if !self.number.is_empty() {
            place.push(&self.number);
        }
        let name = if self.name.is_empty() { "(no name)" } else { &self.name };
        if place.is_empty() {
            format!("Line {}: {name}", self.line)
        } else {
            format!("Line {}: {name} ({})", self.line, place.join(" · "))
        }
    }
}

/// A CSV export, read.
#[derive(Debug)]
pub struct Parsed {
    pub rows: Vec<Row>,
    /// The app it came from, e.g. "Collectr".
    pub format: &'static str,
    /// Notes about columns and rows that weren't used, for the top of the report.
    pub warnings: Vec<String>,
    /// The header line as it appears in the file.
    pub header: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Field {
    Name,
    SetCode,
    SetName,
    /// A "Set" column, which holds a name in some files and a code in others.
    Set,
    Number,
    TcgdexId,
    Quantity,
    Finish,
    Condition,
    /// A grading company's grade, e.g. "PSA 10".
    Grade,
    Language,
    Price,
    Date,
    Tags,
    /// The game a row's card is from, in apps that keep several.
    Game,
}

/// Normalized header names (lowercase, '_' and '-' as spaces) for each field, matched
/// whole, so "market price" can't be mistaken for the price paid. A field's earlier
/// names win over its later ones when a file has both.
const HEADER_ALIASES: &[(Field, &[&str])] = &[
    // The TCGplayer app's "Simple Name" leaves out the number its "Name" may carry.
    (Field::Name, &["simple name", "name", "card name", "product name", "card", "card title", "title"]),
    (Field::SetCode, &["set code", "setcode", "set id", "expansion code"]),
    (Field::SetName, &["set name", "expansion", "expansion name", "series"]),
    (Field::Set, &["set", "edition"]),
    (Field::Number, &["collector number", "card number", "number", "collector no", "collector #", "card #", "card no", "no", "#"]),
    (Field::TcgdexId, &["tcgdex id"]),
    (Field::Quantity, &["quantity", "count", "qty", "amount", "total quantity", "owned"]),
    (Field::Finish, &["finish", "printing", "variance", "variant", "printing variance", "foil"]),
    (Field::Condition, &["condition", "card condition", "cond"]),
    (Field::Grade, &["grade"]),
    (Field::Language, &["language", "lang"]),
    (
        Field::Price,
        &[
            "price paid",
            "purchase price",
            "average cost paid",
            "cost paid",
            "price bought",
            "acquired price",
            "purchase cost",
            "buy price",
            "cost",
        ],
    ),
    (Field::Date, &["acquired date", "date acquired", "purchase date", "date purchased", "date bought", "date added", "added"]),
    (Field::Tags, &["tags", "tag", "labels", "label"]),
    (Field::Game, &["category", "game", "tcg", "product line"]),
];

/// The app a file with these normalized headers came from.
fn detect_format(h: &HashSet<&str>) -> &'static str {
    let has = |names: &[&str]| names.iter().all(|n| h.contains(n));
    if has(&["tcgdex id", "price paid"]) {
        "TCG Binder CSV"
    } else if has(&["portfolio name", "product name"]) {
        "Collectr"
    } else if has(&["simple name"]) || has(&["sku", "product id"]) {
        "TCGplayer"
    } else {
        "Generic CSV"
    }
}

/// Reads a CSV export. Rows with no copies (a wishlist's) are left out, and so are rows
/// for other games, with a warning.
pub fn parse_csv(data: &[u8]) -> Result<Parsed> {
    let CsvFile { headers, normalized, header, records } = read_csv(data)?;
    let cols: HashMap<Field, usize> = HEADER_ALIASES
        .iter()
        .filter_map(|(f, names)| names.iter().find_map(|n| normalized.iter().position(|h| h == n)).map(|i| (*f, i)))
        .collect();
    let has = |f: Field| cols.contains_key(&f);
    if !has(Field::Name) && !has(Field::TcgdexId) {
        bail!("unrecognized file: no card name column found in the header");
    }
    let column_name = |f: Field| cols.get(&f).map_or("", |i| headers[*i].trim()).to_string();

    let (mut price_misses, mut date_misses) = (Misses::default(), Misses::default());
    let (mut tags_skipped, mut other_games) = (0, 0);
    let mut rows = Vec::new();
    for rec in &records {
        let get = |f: Field| cols.get(&f).map_or("", |i| rec.get(*i));
        if get(Field::Name).is_empty() && get(Field::TcgdexId).is_empty() {
            continue;
        }
        let quantity = if has(Field::Quantity) { parse_int_loose(get(Field::Quantity)) } else { 1 };
        if quantity <= 0 {
            continue;
        }
        let game = normalize_name(get(Field::Game));
        // "Cards" and the like name no game.
        if !game.is_empty() && !game.contains("pokemon") && OTHER_GAMES.iter().any(|g| game.contains(g)) {
            other_games += 1;
            continue;
        }
        let price = try_price(get(Field::Price));
        price_misses.note(get(Field::Price), price.is_some());
        let date = parse_date(get(Field::Date));
        date_misses.note(get(Field::Date), !date.is_empty());
        let mut tags = read_tags(get(Field::Tags), &mut tags_skipped);
        tags.extend(grade_tag(get(Field::Grade)));
        // Some exports have no finish column but "Near Mint Holofoil" as the condition.
        let finish = parse_finish(get(Field::Finish)).or_else(|| parse_finish(get(Field::Condition)));
        let mut language = get(Field::Language).to_string();
        if language.is_empty() && game.contains("japan") {
            language = "Japanese".into(); // Collectr's "Pokemon Japan"
        }
        let (name, name_number) = split_name(get(Field::Name));
        let number = Some(get(Field::Number)).filter(|n| !n.is_empty()).unwrap_or(name_number);
        rows.push(Row {
            line: rec.line,
            name: name.to_string(),
            sets: [Field::SetCode, Field::Set, Field::SetName].map(get).iter().filter(|s| !s.is_empty()).map(|s| s.to_string()).collect(),
            number: number.to_string(),
            tcgdex_id: get(Field::TcgdexId).to_string(),
            quantity,
            finish,
            condition: Condition::parse(get(Field::Condition)),
            language,
            price_paid: price.unwrap_or(0.0),
            acquired_date: date,
            tags: normalize_tags(&tags).unwrap_or_default(),
            text: rec.text.clone(),
        });
    }

    let mut warnings = Vec::new();
    if !has(Field::Quantity) {
        warnings.push("No quantity column was found, so every row was counted as 1 copy.".to_string());
    }
    if other_games > 0 {
        let rows = if other_games == 1 { "row for another game was" } else { "rows for other games were" };
        warnings.push(format!("{other_games} {rows} left out."));
    }
    warnings.extend(price_misses.warning("price", &column_name(Field::Price)));
    warnings.extend(date_misses.warning("date", &column_name(Field::Date)));
    warnings.extend(skipped_tags_warning(tags_skipped));
    Ok(Parsed { rows, format: detect_format(&normalized.iter().map(String::as_str).collect()), warnings, header })
}

/// Other games apps keep beside Pokémon, as `normalize_name` leaves them. Only a game
/// named here is left out: a "Category" may also say "Trainer" or "Single".
const OTHER_GAMES: &[&str] =
    &["magic", "mtg", "yugioh", "lorcana", "onepiece", "digimon", "dragonball", "fleshandblood", "starwars", "weiss", "riftbound"];

/// A name without the number some apps add to it ("Charizard ex - 199/165"), and that
/// number ("" when there's none).
fn split_name(name: &str) -> (&str, &str) {
    match name.rsplit_once(" - ") {
        Some((n, number)) if number.contains(|c: char| c.is_ascii_digit()) && !number.trim().contains(' ') => (n.trim(), number.trim()),
        _ => (name, ""),
    }
}

/// The finish a printing's name says ("Reverse Holofoil", "1st Edition Holofoil"), or
/// `None` if it says none ("Unlimited" may be either normal or holo).
pub fn parse_finish(raw: &str) -> Option<&'static str> {
    let f = normalize_name(raw);
    if f.contains("1stedition") || f.contains("firstedition") {
        Some(FIRST_EDITION)
    } else if f.contains("reverse") {
        Some(REVERSE)
    } else if f.contains("nonholo") || f.contains("nonfoil") || f.contains("normal") {
        Some(NORMAL)
    } else if f.contains("holo") || f.contains("foil") || matches!(f.as_str(), "true" | "yes") {
        Some(HOLO)
    } else if matches!(f.as_str(), "false" | "no") {
        Some(NORMAL)
    } else {
        None
    }
}

/// A graded card's grade as a tag, since the app keeps no grades of its own.
fn grade_tag(grade: &str) -> Option<String> {
    let none = matches!(normalize_name(grade).as_str(), "" | "ungraded" | "raw" | "none" | "na" | "0");
    if none { None } else { clean_user_tag(grade).ok() }
}
