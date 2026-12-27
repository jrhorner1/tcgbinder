//! A fake TCGdex for tests (with the `testing` feature, for other crates' tests too).

use serde_json::{Value, json};

pub use tcgbinder_core::testing::{FakeServer, Reply, Request};

use crate::tcgdex;

/// The fake's sets: 151 (sv03.5, 165 printed of 207), Base Set (base1, 102), a
/// Pokémon TCG Pocket set (A1) and Jumbo cards, listed with no cards, both of which the
/// app leaves out.
pub fn sets() -> Value {
    json!([
        { "id": "sv03.5", "name": "151", "releaseDate": "2023-09-22", "serie": { "id": "sv", "name": "Scarlet & Violet" },
          "cardCount": { "total": 207, "official": 165 }, "cards": [{ "id": "sv03.5-001" }] },
        { "id": "base1", "name": "Base Set", "releaseDate": "1999-01-09", "serie": { "id": "base", "name": "Base" },
          "cardCount": { "total": 102, "official": 102 }, "cards": [{ "id": "base1-4" }] },
        { "id": "A1", "name": "Genetic Apex", "releaseDate": "2024-10-30", "serie": { "id": "tcgp", "name": "Pokémon TCG Pocket" },
          "cardCount": { "total": 286, "official": 226 }, "cards": [{ "id": "A1-036" }] },
        { "id": "jumbo", "name": "Jumbo cards", "releaseDate": "2000-02-01", "serie": { "id": "misc", "name": "Misc" },
          "cardCount": { "total": 160, "official": 160 }, "cards": [] },
    ])
}

/// The fake's cards in full, prices included:
/// - sv03.5-001 Bulbasaur (normal $0.33, reverse holo $0.80)
/// - sv03.5-006 Charizard ex (holo $7.50), with an attack
/// - sv03.5-010 Caterpie (no prices)
/// - base1-4 Charizard (holo $999.65, 1st edition $9,000)
/// - A1-036 Charizard ex, from Pocket
pub fn cards() -> Vec<Value> {
    let tcgplayer = |prices: &[(&str, f64)]| {
        let mut m = serde_json::Map::from_iter([("unit".to_string(), json!("USD")), ("updated".into(), json!("2026-11-30T16:33:46Z"))]);
        for (k, v) in prices {
            m.insert(k.to_string(), json!({ "productId": 502552, "marketPrice": v, "midPrice": v + 0.1 }));
        }
        json!({ "tcgplayer": m })
    };
    let variants = |normal: bool, reverse: bool, holo: bool, first: bool| json!({ "normal": normal, "reverse": reverse, "holo": holo, "firstEdition": first, "wPromo": false });
    vec![
        json!({ "id": "sv03.5-001", "localId": "001", "name": "Bulbasaur", "image": "https://assets.tcgdex.net/en/sv/sv03.5/001",
            "rarity": "Common", "category": "Pokemon", "hp": 70, "types": ["Grass"], "stage": "Basic", "regulationMark": "G",
            "illustrator": "Yuu Nishida", "set": { "id": "sv03.5", "name": "151" }, "variants": variants(true, true, false, false),
            "pricing": tcgplayer(&[("normal", 0.33), ("reverse-holofoil", 0.8)]) }),
        json!({ "id": "sv03.5-006", "localId": "006", "name": "Charizard ex", "image": "https://assets.tcgdex.net/en/sv/sv03.5/006",
            "rarity": "Double rare", "category": "Pokemon", "hp": 330, "types": ["Fire"], "stage": "Stage2", "regulationMark": "G",
            "set": { "id": "sv03.5", "name": "151" }, "variants": variants(false, false, true, false),
            "attacks": [{ "cost": ["Fire", "Fire", "Fire", "Fire"], "name": "Explosive Vortex", "damage": 330,
                "effect": "Discard 3 Energy from this Pokémon." }],
            "pricing": tcgplayer(&[("holofoil", 7.5)]) }),
        json!({ "id": "sv03.5-010", "localId": "010", "name": "Caterpie", "image": "https://assets.tcgdex.net/en/sv/sv03.5/010",
            "rarity": "Common", "category": "Pokemon", "hp": 50, "types": ["Grass"], "stage": "Basic",
            "set": { "id": "sv03.5", "name": "151" }, "variants": variants(true, true, false, false) }),
        json!({ "id": "base1-4", "localId": "4", "name": "Charizard", "image": "https://assets.tcgdex.net/en/base/base1/4",
            "rarity": "Rare", "category": "Pokemon", "hp": 120, "types": ["Fire"], "stage": "Stage2",
            "set": { "id": "base1", "name": "Base Set" }, "variants": variants(false, false, true, true),
            "pricing": tcgplayer(&[("holofoil", 999.65), ("1stEditionHolofoil", 9000.0)]) }),
        json!({ "id": "A1-036", "localId": "036", "name": "Charizard ex", "rarity": "Four Diamond", "category": "Pokemon",
            "set": { "id": "A1", "name": "Genetic Apex" }, "variants": variants(true, false, false, false) }),
    ]
}

/// A fake TCGdex: GET /en/cards/{id} answers a card in full (404 if unknown); GraphQL
/// answers `sets` and `cards` (filtered by name, as TCGdex does: containing it, any
/// case, `eq:` for exactly; and by ID containing a text), in one page, without prices.
pub fn server() -> (tcgdex::Client, FakeServer) {
    let srv = FakeServer::start(|req| {
        if let Some(id) = req.path.strip_prefix("/en/cards/") {
            return match cards().into_iter().find(|c| c["id"] == id) {
                Some(c) => Reply::json(&c),
                None => Reply::status(404, r#"{"status":404}"#),
            };
        }
        if req.path != "/graphql" {
            return Reply::status(404, r#"{"status":404}"#);
        }
        let body: Value = serde_json::from_slice(&req.body).unwrap_or_default();
        let query = body["query"].as_str().unwrap_or("");
        if !query.contains("cards(") {
            return Reply::json(&json!({ "data": { "sets": sets() } }));
        }
        let vars = &body["variables"];
        if vars["page"].as_u64().unwrap_or(1) > 1 {
            return Reply::json(&json!({ "data": { "cards": [] } }));
        }
        let name = vars["filters"]["name"].as_str().unwrap_or("").to_lowercase();
        let id = vars["filters"]["id"].as_str().unwrap_or("");
        let found: Vec<Value> = cards()
            .into_iter()
            .filter(|c| {
                let n = c["name"].as_str().unwrap_or("").to_lowercase();
                let name_ok = match name.strip_prefix("eq:") {
                    Some(exact) => n == exact,
                    None => n.contains(&name),
                };
                name_ok && c["id"].as_str().unwrap_or("").contains(id)
            })
            .map(|mut c| {
                c.as_object_mut().unwrap().remove("pricing");
                c
            })
            .collect();
        Reply::json(&json!({ "data": { "cards": found } }))
    });
    (tcgdex::Client::unlimited(&srv.url), srv)
}
