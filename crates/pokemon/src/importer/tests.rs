use super::*;
use crate::{FIRST_EDITION, HOLO, REVERSE, testing};
use tcgbinder_core::Condition;
use tcgbinder_core::collection::write_csv;
use tcgbinder_core::game::Game;

/// Collectr's header, from a public sample export, with made-up rows.
const COLLECTR: &[u8] = include_bytes!("../../tests/collectr-export.txt");

fn game() -> (Pokemon, testing::FakeServer, tempfile::TempDir) {
    let (client, srv) = testing::server();
    let g = Pokemon::with_client(client);
    let dir = tempfile::tempdir().unwrap();
    g.open(dir.path()).unwrap();
    (g, srv, dir)
}

fn read(csv: &[u8]) -> (Vec<Card>, ImportReport) {
    let (g, _srv, _dir) = game();
    g.import(csv, &mut |_, _| {}).unwrap()
}

/// Each purchase as (card ID, finish, condition, quantity).
fn purchases(cards: &[Card]) -> Vec<(String, String, Condition, i64)> {
    cards
        .iter()
        .flat_map(|c| c.purchase_rows().into_iter().map(|r| (c.id.clone(), r.finish.clone(), r.condition, r.purchase.quantity)))
        .collect()
}

fn owned(id: &str, finish: &str, condition: Condition, quantity: i64) -> (String, String, Condition, i64) {
    (id.into(), finish.into(), condition, quantity)
}

#[test]
fn collectr_export() {
    let (g, srv, _dir) = game();
    let mut seen = Vec::new();
    let (cards, report) = g.import(COLLECTR, &mut |done, total| seen.push((done, total))).unwrap();
    assert_eq!(
        purchases(&cards),
        [
            owned("sv03.5-001", NORMAL, Condition::NearMint, 3),
            owned("sv03.5-001", REVERSE, Condition::LightPlay, 2),
            owned("sv03.5-006", HOLO, Condition::NearMint, 1),
            owned("base1-4", FIRST_EDITION, Condition::NearMint, 1),
        ]
    );
    assert_eq!((cards[0].set.as_str(), cards[0].set_name.as_str(), cards[0].collector_number.as_str()), ("SV03.5", "151", "001"));
    let bought = cards[0].purchase_rows()[0].purchase.clone();
    assert_eq!((bought.price_paid, bought.acquired_date.as_str()), (0.25, "2026-01-05"), "what was paid, not the market price");
    assert_eq!(cards[3].purchase_rows()[0].purchase.tags, ["PSA 9"], "a grade is kept as a tag");

    assert_eq!((report.format.as_str(), report.rows), ("Collectr", 6), "not the Magic row, nor the one with no copies");
    assert!(report.approximate.is_empty(), "{:?}", report.notes);
    assert_eq!(report.unmatched.iter().map(|u| u.line).collect::<Vec<_>>(), [6, 7], "a card not in the set, and a Japanese one");
    let text = std::str::from_utf8(COLLECTR).unwrap();
    assert_eq!(report.unmatched[0].text, text.lines().nth(5).unwrap());
    assert_eq!(report.header, text.lines().next().unwrap());
    assert_eq!(
        report.notes,
        [
            "1 row for another game was left out.",
            "Not imported (2):",
            "  Line 6: Mewtwo ex (Scarlet & Violet 151 · 150/165): no card with this name",
            "  Line 7: Bulbasaur (Pokemon Card 151 · 001/165): only English cards can be imported",
        ]
    );
    assert_eq!(seen.last(), Some(&(6, 6)));
    assert!(srv.calls.lock().unwrap().len() <= 4, "the sets, two sets' cards and one name, not a request per row");
}

#[test]
fn tcgplayer_app_export() {
    let (cards, report) = read(
        b"Quantity,Name,Simple Name,Set,Card Number,Set Code,Printing,Condition,Language,Rarity,Product ID,SKU\n\
          2,Charizard ex - 006/165,Charizard ex,SV: Scarlet & Violet 151,006/165,MEW,Holofoil,Near Mint,English,Double Rare,502552,1\n\
          1,Bulbasaur,Bulbasaur,SV: Scarlet & Violet 151,001/165,MEW,Reverse Holofoil,Moderately Played,English,Common,502553,2\n",
    );
    assert_eq!(
        purchases(&cards),
        [owned("sv03.5-006", HOLO, Condition::NearMint, 2), owned("sv03.5-001", REVERSE, Condition::Moderate, 1)]
    );
    assert_eq!((report.format.as_str(), report.notes.len()), ("TCGplayer", 0));
}

#[test]
fn this_apps_own_export_reads_back() {
    let (g, _srv, _dir) = game();
    let (cards, _) = g.import(COLLECTR, &mut |_, _| {}).unwrap();
    let csv = write_csv(&cards, g.catalog_id_label()).unwrap();
    let (again, report) = g.import(&csv, &mut |_, _| {}).unwrap();
    assert_eq!(again, cards);
    assert_eq!(report.format, "TCG Binder CSV");
    assert!(report.notes.is_empty() && report.unmatched.is_empty(), "{:?}", report.notes);
}

#[test]
fn generic_files_and_partial_rows() {
    let (cards, report) = read(
        b"Card,Set,Number\n\
          Charizard ex - 006/165,,\n\
          Caterpie,151,999\n\
          Bulbasaur,,\n\
          Charizard,Some Unknown Set,4/102\n\
          Charizard,Some Unknown Set,5/102\n\
          Charizard ex,Obsidian Flames,\n",
    );
    let got: Vec<&str> = cards.iter().map(|c| c.id.as_str()).collect();
    assert_eq!(got, ["sv03.5-006", "sv03.5-010", "sv03.5-001", "base1-4"]);
    assert_eq!(purchases(&cards)[0].1, HOLO, "with no finish column, the finish the card comes in");
    assert_eq!(report.approximate, [1, 2, 3], "a wrong number, no set or number, and a set that isn't known");
    assert_eq!(
        report.unmatched.iter().map(|u| u.line).collect::<Vec<_>>(),
        [6, 7],
        "a name alone isn't enough when the file's set isn't found"
    );
    assert_eq!(report.format, "Generic CSV");
    assert_eq!(report.notes[0], "No quantity column was found, so every row was counted as 1 copy.");
}

#[test]
fn files_that_cannot_be_read() {
    let (g, _srv, _dir) = game();
    let error = |csv: &[u8]| g.import(csv, &mut |_, _| {}).unwrap_err().to_string();
    assert!(error(b"foo,bar\n1,2\n").contains("no card name column"));
    assert!(error(b"").contains("empty"));
    assert!(error(b"Name,Quantity\nBulbasaur,0\n").contains("no Pokémon card rows"));
}

#[test]
fn tcgdex_out_of_reach_fails_the_import() {
    let srv = testing::FakeServer::start(|_| testing::Reply::status(404, "{}"));
    let g = Pokemon::with_client(crate::tcgdex::Client::unlimited(&srv.url));
    let dir = tempfile::tempdir().unwrap();
    g.open(dir.path()).unwrap();
    let e = g.import(COLLECTR, &mut |_, _| {}).unwrap_err().to_string();
    assert!(e.contains("couldn't be loaded from TCGdex"), "{e}");
}

#[test]
fn finishes() {
    for (raw, want) in [
        ("Normal", Some(NORMAL)),
        ("Holofoil", Some(HOLO)),
        ("Reverse Holofoil", Some(REVERSE)),
        ("reverse-holofoil", Some(REVERSE)),
        ("1st Edition Holofoil", Some(FIRST_EDITION)),
        ("1st-edition", Some(FIRST_EDITION)),
        ("Unlimited Holofoil", Some(HOLO)),
        ("Unlimited", None),
        ("Non-Holo", Some(NORMAL)),
        ("Near Mint Holofoil", Some(HOLO)),
        ("Near Mint", None),
        ("", None),
    ] {
        assert_eq!(formats::parse_finish(raw), want, "{raw}");
    }
    let v = |f: &[&str]| f.iter().map(|s| s.to_string()).collect::<Vec<_>>();
    assert_eq!(choose_finish(None, &v(&[HOLO, FIRST_EDITION])), HOLO);
    assert_eq!(choose_finish(Some(HOLO), &v(&[NORMAL])), HOLO, "kept as the file says");
    let (cards, _) = read(b"Name,Set,Number,Printing\nCaterpie,151,10,Holofoil\nCaterpie,151,10,Normal\n");
    assert_eq!(cards[0].finishes, [NORMAL, HOLO, REVERSE], "a finish TCGdex leaves out is added");
    assert_eq!(cards[1].finishes, cards[0].finishes);
}

/// Imports a real export through the live TCGdex and prints the report; skipped unless
/// POKEMON_IMPORT_FILE points at a CSV.
#[test]
fn live_import() {
    let Ok(path) = std::env::var("POKEMON_IMPORT_FILE") else { return };
    let dir = tempfile::tempdir().unwrap();
    let g = Pokemon::default();
    g.open(dir.path()).unwrap();
    let (cards, report) = g.import(&std::fs::read(path).unwrap(), &mut |_, _| {}).unwrap();
    for (c, (id, finish, condition, quantity)) in cards.iter().zip(purchases(&cards)) {
        eprintln!("{quantity} {} ({} · {}) {finish} {} [{id}]", c.name, c.set_name, c.collector_number, condition.code());
    }
    let copies: i64 = cards.iter().map(Card::copy_count).sum();
    eprintln!("{}: {} rows, {copies} cards, {} unmatched", report.format, report.rows, report.unmatched.len());
    eprintln!("{}", report.notes.join("\n"));
}
