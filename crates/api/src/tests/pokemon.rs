//! A second game beside Magic: Pokémon over a fake TCGdex.

use super::*;

use tcgbinder_core::game::Game;
use tcgbinder_pokemon::{Pokemon, testing as tcgdex};

/// The API with Magic (the usual fixture's) and Pokémon, with nothing owned.
fn two_games() -> (Api, Fixture, tcgdex::FakeServer, TempDir) {
    let f = fixture();
    let (client, srv) = tcgdex::server();
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path().join("collection.json"), tcgbinder_pokemon::ID).unwrap();
    let pokemon = Pokemon::with_client(client);
    pokemon.open(dir.path()).unwrap();
    let svc = Arc::new(GameService::from_store(Box::new(pokemon), store).unwrap());
    let api = Api::new("TCG Binder", "test", Client::Web, Arc::new(SettingsStore::memory()), vec![f.svc.clone(), svc]);
    (api, f, srv, dir)
}

#[test]
fn each_game_has_its_card_back() {
    let (api, _f, _srv, _dir) = two_games();
    let games = get(&api, "/api/info")["games"].clone();
    assert_eq!(games[0]["ID"], "mtg");
    assert!(games[0]["CardBack"].as_str().unwrap().starts_with("https://backs.scryfall.io/"));
    assert_eq!(games[1]["ID"], "pokemon");
    assert_eq!(games[1]["CardBack"], "/api/games/pokemon/card-back");

    let resp = api.handle(&request("GET", "/api/games/pokemon/card-back", Vec::new()));
    assert_eq!(resp.status(), 200);
    assert_eq!(resp.headers()["content-type"], "image/webp");
    assert!(resp.body().starts_with(b"RIFF"), "a WebP picture");
    let (status, _) = call(&api, "GET", "/api/games/mtg/card-back", None);
    assert_eq!(status, 404, "Magic's is on the web");
}

#[test]
fn a_search_result_is_priced_when_added() {
    let (api, _f, _srv, _dir) = two_games();
    let found = get(&api, "/api/games/pokemon/search?text=bulbasaur");
    let card = found["cards"][0].clone();
    assert_eq!(card["id"], "sv03.5-001");
    assert!(card.get("market").is_none(), "search results carry no prices");

    let body = json!({ "card": card, "quantity": 2, "finish": "reverse-holofoil", "condition": "NM" });
    let (status, r) = call(&api, "POST", "/api/games/pokemon/cards", Some(body));
    assert_eq!(status, 200, "{r}");
    let owned = &get(&api, "/api/games/pokemon/card?key=sv03.5-001")["card"];
    assert_eq!(owned["market"]["reverse-holofoil"], 0.8);
    assert_eq!(owned["market_value"], 1.6);

    let filters = get(&api, "/api/games/pokemon/filters");
    assert_eq!(filters["finishNames"]["reverse-holofoil"], "Reverse Holo");
    assert_eq!(filters["filters"][0]["Name"], "Type");
    assert_eq!(filters["cardTypes"], json!([]), "Pokémon has no card type breakdown to choose from");
    let magic = get(&api, "/api/games/mtg/filters");
    assert_eq!(magic["cardTypes"][0], "Creature");

    // Each game's words where cards are added.
    let words = &filters["addWords"];
    assert_eq!((words["basics"].as_str(), words["cardsPerPack"].as_u64()), (Some("basic Energy"), Some(10)));
    assert_eq!(words["listExample"], "", "Pokémon lists can't be pasted yet");
    assert!(words["presets"].as_array().unwrap().iter().any(|p| p["label"] == "Elite Trainer Box" && p["basics"] == 45));
    assert_eq!(magic["addWords"]["basics"], "basic lands");
    assert!(magic["addWords"]["listExample"].as_str().unwrap().contains("Lightning Bolt"));
}

#[test]
fn browsing_a_set() {
    let (api, _f, _srv, _dir) = two_games();
    let sets = get(&api, "/api/games/pokemon/catalog/sets");
    let codes: Vec<&str> = sets["sets"].as_array().unwrap().iter().map(|s| s["code"].as_str().unwrap()).collect();
    assert!(codes.contains(&"SV03.5") && !codes.contains(&"A1"), "{codes:?}");
    let page = get(&api, "/api/games/pokemon/search?set=SV03.5");
    let numbers: Vec<&str> = page["cards"].as_array().unwrap().iter().map(|c| c["collector_number"].as_str().unwrap()).collect();
    assert_eq!(numbers.len(), 3, "{numbers:?}");
}

#[test]
fn importing_a_collectr_export() {
    let (api, _f, _srv, _dir) = two_games();
    let csv = include_bytes!("../../../pokemon/tests/collectr-export.txt").to_vec();
    let resp = api.handle(&request("POST", "/api/games/pokemon/import?preview=1", csv));
    assert_eq!(resp.status(), 200);
    let p: Value = serde_json::from_slice(resp.body()).unwrap();
    assert_eq!((p["format"].as_str(), p["copies"].as_i64(), p["cards"].as_i64()), (Some("Collectr"), Some(7), Some(3)));
    assert_eq!(p["unmatched"].as_array().unwrap().len(), 2);
    assert_eq!(get(&api, "/api/games/pokemon/cards")["cards"], json!([]), "a preview saves nothing");

    let (status, r) = call(&api, "POST", "/api/games/pokemon/import/commit", Some(json!({ "token": p["token"] })));
    assert_eq!((status, r["cards"].as_i64()), (200, Some(7)), "{r}");
    let owned = &get(&api, "/api/games/pokemon/card?key=sv03.5-001")["card"];
    assert_eq!(owned["market"]["reverse-holofoil"], 0.8, "priced once imported");
}
