use super::*;

/// The game over the fake TCGdex, with a data folder for its caches.
fn game() -> (Pokemon, testing::FakeServer, tempfile::TempDir) {
    let (client, srv) = testing::server();
    let g = Pokemon::with_client(client);
    let dir = tempfile::tempdir().unwrap();
    g.open(dir.path()).unwrap();
    (g, srv, dir)
}

#[test]
fn a_card_in_full() {
    let (g, _srv, _dir) = game();
    let c = g.card("base1-4").unwrap().expect("Base Set Charizard");
    assert_eq!(
        (c.name.as_str(), c.set.as_str(), c.set_name.as_str(), c.collector_number.as_str()),
        ("Charizard", "BASE1", "Base Set", "4")
    );
    assert_eq!(c.released_at, "1999-01-09", "from the set list");
    assert_eq!(c.finishes, [HOLO, FIRST_EDITION]);
    assert_eq!(c.market, BTreeMap::from([(HOLO.to_string(), 999.65), (FIRST_EDITION.to_string(), 9000.0)]));
    assert_eq!(c.image_uri, "https://assets.tcgdex.net/en/base/base1/4/high.webp");
    assert_eq!(c.type_line, "Pokémon — Stage 2 · Fire");
    assert_eq!(c.attrs["hp"], 120);
    assert_eq!(c.attr_strings("types"), ["Fire"]);
    assert!(g.card("nope-1").unwrap().is_none());
    assert!(g.card("A1-036").unwrap().is_none(), "Pokémon TCG Pocket is left out");
}

#[test]
fn attacks_make_the_rules_text() {
    let (g, _srv, _dir) = game();
    let c = g.card("sv03.5-006").unwrap().unwrap();
    assert_eq!(c.rules_text, "[Fire Fire Fire Fire] Explosive Vortex 330: Discard 3 Energy from this Pokémon.");
    let rows: Vec<String> = g.details(&c).iter().map(|r| format!("{}: {}", r.label, r.value)).collect();
    assert_eq!(rows, ["HP: 330", "Type: Fire", "Regulation mark: G"]);
}

#[test]
fn search_leaves_out_pocket_and_puts_new_sets_first() {
    let (g, _srv, _dir) = game();
    let page = g.search("charizard", "", "").unwrap();
    let ids: Vec<&str> = page.cards.iter().map(|c| c.id.as_str()).collect();
    assert_eq!(ids, ["sv03.5-006", "base1-4"]);
    assert!(page.next_page.is_empty());
    assert!(page.cards.iter().all(|c| c.market.is_empty()), "search results carry no prices");

    let in_set = g.search("charizard", "base1", "").unwrap();
    assert_eq!(in_set.cards.iter().map(|c| c.id.as_str()).collect::<Vec<_>>(), ["base1-4"]);
    assert!(g.search("charizard", "nope", "").unwrap().cards.is_empty(), "an unknown set finds nothing");
    assert!(g.search("", "", "").unwrap().cards.is_empty());
}

#[test]
fn a_sets_cards_in_number_order() {
    let (g, srv, _dir) = game();
    let cards = g.set_cards("SV03.5").unwrap();
    let numbers: Vec<&str> = cards.iter().map(|c| c.collector_number.as_str()).collect();
    assert_eq!(numbers, ["001", "006", "010"]);
    assert_eq!(cards[0].finishes, [NORMAL, REVERSE]);
    let calls = srv.calls.lock().unwrap().len();
    g.set_cards("sv03.5").unwrap();
    assert_eq!(srv.calls.lock().unwrap().len(), calls, "kept for the session");
}

#[test]
fn sets_leave_out_pocket_and_are_cached() {
    let (g, srv, dir) = game();
    let sets = g.sets().unwrap();
    let mut codes: Vec<&str> = sets.keys().map(String::as_str).collect();
    codes.sort();
    assert_eq!(codes, ["BASE1", "SV03.5"], "not Pocket's, nor Jumbo cards (listed, but no cards)");
    let s = &sets["SV03.5"];
    assert_eq!((s.name.as_str(), s.card_count, s.printed_size, s.released_at.as_str()), ("151", 207, 165, "2023-09-22"));
    assert!(dir.path().join("tcgdex-sets.json").exists());

    // Another session reads the file rather than asking again.
    let again = Pokemon::with_client(tcgdex::Client::unlimited(&srv.url));
    again.open(dir.path()).unwrap();
    let calls = srv.calls.lock().unwrap().len();
    assert_eq!(again.sets().unwrap().len(), 2);
    assert_eq!(srv.calls.lock().unwrap().len(), calls);
}

#[test]
fn refresh_asks_for_each_card() {
    let (g, _srv, _dir) = game();
    let ids: Vec<String> = ["sv03.5-001", "sv03.5-010", "gone-1"].iter().map(|s| s.to_string()).collect();
    let mut seen = Vec::new();
    let got = g.refresh(&ids, &mut |done, total| seen.push((done, total))).unwrap();
    assert_eq!(got["sv03.5-001"].market, BTreeMap::from([(NORMAL.to_string(), 0.33), (REVERSE.to_string(), 0.8)]));
    assert!(got["sv03.5-010"].market.is_empty(), "no prices");
    assert!(!got.contains_key("gone-1"));
    assert_eq!(seen, [(1, 3), (2, 3), (3, 3)]);
}

#[test]
fn printings_have_the_same_name() {
    let (g, _srv, _dir) = game();
    let c = g.card("sv03.5-006").unwrap().unwrap();
    let ids: Vec<String> = g.printings(&c, "").unwrap().into_iter().map(|p| p.id).collect();
    assert_eq!(ids, ["sv03.5-006"], "not Charizard, nor Pocket's Charizard ex");
}

#[test]
fn prices_by_finish() {
    let p: tcgdex::Pricing = serde_json::from_value(serde_json::json!({ "tcgplayer": {
        "unit": "USD", "updated": "2026-11-30",
        "unlimitedHolofoil": { "marketPrice": 5.0 }, "holofoil": { "marketPrice": 6.0 },
        "1stEditionNormal": { "midPrice": 2.0 }, "reverseHolofoil": { "marketPrice": 0.0, "midPrice": 1.5 },
        "weird": { "marketPrice": 9.0 },
    }}))
    .unwrap();
    let m = market_from_pricing(&p);
    assert_eq!(m, BTreeMap::from([(HOLO.into(), 6.0), (FIRST_EDITION.into(), 2.0), (REVERSE.into(), 1.5)]));
}

#[test]
fn filters_and_breakdowns() {
    let mut c = Card::default();
    c.set_attr("types", vec!["Fire"]);
    c.set_attr("category", "Pokemon");
    assert!(matches_type(&c, "fire") && !matches_type(&c, "Water"));
    assert!(matches_category(&c, "Pokémon") && !matches_category(&c, "Trainer"));
    assert_eq!((type_labels(&c), category_labels(&c)), (vec!["Fire".to_string()], vec!["Pokémon".to_string()]));
    assert!(number_order("6") < number_order("10"));
    assert!(number_order("165") < number_order("TG01"));
    let g = Pokemon::default();
    assert_eq!(g.finish_name(REVERSE), "Reverse Holo");
    assert!(matches!(g.card_back(), CardBack::Image { media_type: "image/webp", bytes } if bytes.len() > 1000));
}

#[test]
fn trainers_and_energy() {
    let t: tcgdex::Card = serde_json::from_value(serde_json::json!({
        "category": "Trainer", "trainerType": "Supporter", "effect": "Draw 3 cards." }))
    .unwrap();
    assert_eq!((type_line(&t), rules_text(&t)), ("Trainer — Supporter".to_string(), "Draw 3 cards.".to_string()));
    let e: tcgdex::Card = serde_json::from_value(serde_json::json!({ "category": "Energy", "energyType": "Normal" })).unwrap();
    assert_eq!(type_line(&e), "Energy — Basic");
    let basic = Card { type_line: type_line(&e), ..Card::default() };
    assert!(Pokemon::default().is_basic_land(&basic), "basic Energy comes free, as basic lands do");
    assert!(!Pokemon::default().is_basic_land(&Card { type_line: type_line(&t), ..Card::default() }));
}
