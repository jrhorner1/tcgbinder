//! Importing other apps' CSV exports (Collectr, the TCGplayer app, this app's own CSV
//! and generic files): reading the rows (`formats`) and matching each to its TCGdex
//! card (`resolve`).

mod formats;
mod resolve;

use std::collections::HashMap;

use anyhow::{Result, bail};
use tcgbinder_core::collection::{Card, Purchase};
use tcgbinder_core::game::{ImportReport, Progress, UnmatchedRow};

use crate::{NORMAL, Pokemon, sort_finishes};
use resolve::{Match, Resolver};

/// Reads a CSV export and matches its rows to TCGdex's cards. A row that can't be
/// matched with confidence is reported, never guessed; a failure to reach TCGdex fails
/// the import, so its rows aren't mistaken for cards that don't exist.
pub(crate) fn import(game: &Pokemon, data: &[u8], progress: Progress) -> Result<(Vec<Card>, ImportReport)> {
    let parsed = formats::parse_csv(data)?;
    let mut report = ImportReport {
        format: parsed.format.to_string(),
        rows: parsed.rows.len(),
        notes: parsed.warnings,
        header: parsed.header,
        ..ImportReport::default()
    };
    if parsed.rows.is_empty() {
        bail!("no Pokémon card rows found in this {} file", parsed.format);
    }
    let mut resolver = Resolver::new(game)?;
    let total = parsed.rows.len();
    let (mut approximate, mut missing, mut cards) = (Vec::new(), Vec::new(), Vec::new());
    for (n, row) in parsed.rows.into_iter().enumerate() {
        match resolver.resolve(&row)? {
            Match::Found { mut card, by_name_only } => {
                if by_name_only {
                    report.approximate.push(cards.len());
                    approximate.push(format!("  {} → {} · {}", row.describe(), card.set, card.collector_number));
                }
                let finish = choose_finish(row.finish, &card.finishes);
                let purchase =
                    Purchase { quantity: row.quantity, price_paid: row.price_paid, acquired_date: row.acquired_date, tags: row.tags };
                card.add_purchase(&finish, row.condition, purchase);
                cards.push(*card);
            }
            Match::Missing(reason) => {
                tracing::info!(row = row.describe(), reason, "import row not matched");
                missing.push(format!("  {}: {reason}", row.describe()));
                report.unmatched.push(UnmatchedRow { line: row.line, text: row.text });
            }
        }
        progress(n + 1, total);
    }
    list_finishes(&mut cards);
    if !approximate.is_empty() {
        report.notes.push(format!(
            "Matched without a set and number that agree, so the printing may differ ({}) — please check:",
            approximate.len()
        ));
        report.notes.extend(approximate);
    }
    if !missing.is_empty() {
        report.notes.push(format!("Not imported ({}):", missing.len()));
        report.notes.extend(missing);
    }
    Ok((cards, report))
}

/// The finish to record: the row's, else the first the card comes in.
fn choose_finish(want: Option<&'static str>, available: &[String]) -> String {
    want.or_else(|| available.first().map(String::as_str)).unwrap_or(NORMAL).to_string()
}

/// Lists each card's imported finishes among those it comes in: TCGdex's list isn't
/// always complete (it has some holo cards as normal only), and editing a row offers
/// only the finishes listed.
fn list_finishes(cards: &mut [Card]) {
    let mut all: HashMap<String, Vec<String>> = HashMap::new();
    for c in cards.iter() {
        let known = all.entry(c.id.clone()).or_insert_with(|| c.finishes.clone());
        for r in c.purchase_rows() {
            if !known.contains(&r.finish) {
                known.push(r.finish.clone());
            }
        }
    }
    for c in cards {
        c.finishes = all[&c.id].clone();
        sort_finishes(&mut c.finishes);
    }
}

#[cfg(test)]
mod tests;
