//! A small, paced client for TCGdex (<https://tcgdex.dev>): the Pokémon card catalog,
//! with TCGplayer and Cardmarket prices on each card.
//!
//! The REST API answers one card in full (its printings and prices); the GraphQL API
//! answers many cards at once, without prices. TCGdex publishes no hard rate limit but
//! asks apps to be considerate, so requests are spaced and a 429 waits before one retry.

use std::collections::{BTreeMap, HashMap};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};
use reqwest::blocking::Client as HttpClient;
use reqwest::{Method, StatusCode};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

/// The User-Agent sent with every request.
pub const USER_AGENT: &str = concat!("TCGBinder/", env!("CARGO_PKG_VERSION"), " (+https://github.com/jrhorner1/tcgbinder)");

/// The series of Pokémon TCG Pocket, the digital game: its sets are left out.
pub const POCKET_SERIES: &str = "tcgp";

/// The cards in a page of [`Client::find_cards`]: TCGdex's GraphQL answers 100 at a
/// time whatever the count asked for.
pub const PAGE_SIZE: usize = 100;

/// An HTTP error answer from TCGdex.
#[derive(Debug)]
pub struct HttpError {
    pub status: u16,
    pub message: String,
}

impl std::fmt::Display for HttpError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for HttpError {}

/// The HTTP status of a failed request, if it got an answer.
pub fn status_of(e: &anyhow::Error) -> Option<u16> {
    e.downcast_ref::<HttpError>().map(|e| e.status)
}

/// Talks to TCGdex, one request at a time with a gap between them.
pub struct Client {
    /// E.g. `https://api.tcgdex.net/v2`.
    pub base_url: String,
    /// The minimum gap between requests.
    pub gap: Duration,
    /// How long to wait after an HTTP 429 before the one retry; a longer `Retry-After`
    /// header wins.
    pub limited_wait: Duration,
    http: OnceLock<HttpClient>,
    last: Mutex<Option<Instant>>,
}

impl Default for Client {
    fn default() -> Self {
        Client::new("https://api.tcgdex.net/v2")
    }
}

impl Client {
    pub fn new(base_url: &str) -> Client {
        Client {
            base_url: base_url.trim_end_matches('/').to_string(),
            gap: Duration::from_millis(200),
            limited_wait: Duration::from_secs(30),
            http: OnceLock::new(),
            last: Mutex::new(None),
        }
    }

    /// A client without pacing, for tests against a fake server.
    pub fn unlimited(base_url: &str) -> Client {
        Client { gap: Duration::ZERO, limited_wait: Duration::ZERO, ..Client::new(base_url) }
    }

    // Built on first use: the blocking client can't be created on an async runtime's
    // threads, and requests only ever run on worker threads.
    fn http(&self) -> &HttpClient {
        self.http
            .get_or_init(|| HttpClient::builder().user_agent(USER_AGENT).timeout(Duration::from_secs(30)).build().expect("HTTP client"))
    }

    fn wait(&self) {
        let mut last = self.last.lock().unwrap();
        if let Some(next) = last.map(|t| t + self.gap) {
            let now = Instant::now();
            if next > now {
                std::thread::sleep(next - now);
            }
        }
        *last = Some(Instant::now());
    }

    /// Performs a request and decodes a 200 answer. Server and network errors are
    /// retried after short waits; a 429 is retried once. Other errors carry their status
    /// as an [`HttpError`], so callers can treat 404 as "not found".
    fn request<T: DeserializeOwned>(&self, method: Method, path: &str, body: Option<&Value>) -> Result<T> {
        let url = format!("{}{path}", self.base_url);
        let (mut attempt, mut limited) = (0, false);
        loop {
            self.wait();
            let mut req = self.http().request(method.clone(), &url).header("Accept", "application/json");
            if let Some(b) = body {
                req = req.json(b);
            }
            let resp = match req.send() {
                Ok(r) => r,
                Err(e) if attempt < 2 => {
                    tracing::debug!(error = %e, "tcgdex request failed; retrying");
                    attempt += 1;
                    std::thread::sleep(Duration::from_secs(1));
                    continue;
                }
                Err(e) => return Err(e).with_context(|| format!("tcgdex {method} {path}")),
            };
            let status = resp.status();
            if status == StatusCode::TOO_MANY_REQUESTS {
                if limited {
                    let message = "TCGdex is limiting requests from this app; try again in a minute".into();
                    return Err(HttpError { status: status.as_u16(), message }.into());
                }
                limited = true;
                let header = resp.headers().get("retry-after").and_then(|v| v.to_str().ok()).and_then(|v| v.trim().parse::<u64>().ok());
                let wait = self.limited_wait.max(header.map_or(Duration::ZERO, Duration::from_secs));
                tracing::warn!(path, wait_secs = wait.as_secs(), "tcgdex is limiting requests; waiting before one retry");
                std::thread::sleep(wait);
                continue;
            }
            if status.is_server_error() && attempt < 3 {
                attempt += 1;
                std::thread::sleep(Duration::from_secs(attempt));
                continue;
            }
            if status != StatusCode::OK {
                let text: String = resp.text().unwrap_or_default().chars().take(512).collect();
                let message = format!("tcgdex {method} {path}: {status} {}", text.trim());
                return Err(HttpError { status: status.as_u16(), message }.into());
            }
            return resp.json().with_context(|| format!("tcgdex {method} {path}: reading the answer"));
        }
    }

    /// Runs a GraphQL query and returns its `data`; an answer with errors and no data
    /// fails with the first error.
    fn graphql<T: DeserializeOwned>(&self, query: &str, variables: Value) -> Result<T> {
        #[derive(Deserialize)]
        struct Answer<T> {
            data: Option<T>,
            #[serde(default)]
            errors: Vec<GraphError>,
        }
        #[derive(Deserialize)]
        struct GraphError {
            message: String,
        }
        let a: Answer<T> = self.request(Method::POST, "/graphql", Some(&json!({ "query": query, "variables": variables })))?;
        match (a.data, a.errors.first()) {
            (Some(d), _) => Ok(d),
            (None, Some(e)) => bail!("tcgdex: {}", e.message),
            (None, None) => bail!("tcgdex: an empty answer"),
        }
    }

    /// One card in full (with its printings and prices), in English. `None` if there's
    /// no such card.
    pub fn card(&self, id: &str) -> Result<Option<Card>> {
        match self.request(Method::GET, &format!("/en/cards/{}", escape(id)), None) {
            Ok(c) => Ok(Some(c)),
            Err(e) if status_of(&e) == Some(404) => Ok(None),
            Err(e) => Err(e),
        }
    }

    /// One page ([`PAGE_SIZE`] cards; the first is 1) of cards, without prices, matching
    /// a name (as TCGdex matches names: containing it, any case; `eq:` for exactly) and
    /// an ID (containing it: a set's cards are those whose ID contains `<set>-`).
    /// Either may be empty.
    pub fn find_cards(&self, name: &str, id: &str, page: usize) -> Result<Vec<Card>> {
        #[derive(Deserialize)]
        struct Data {
            cards: Vec<Card>,
        }
        let mut filters = serde_json::Map::new();
        if !name.is_empty() {
            filters.insert("name".into(), name.into());
        }
        if !id.is_empty() {
            filters.insert("id".into(), id.into());
        }
        let query = "query($filters: CardsFilters, $page: Int!, $count: Float) { \
            cards(filters: $filters, pagination: { page: $page, count: $count }) { \
            id localId name image rarity category hp types stage regulationMark illustrator energyType trainerType \
            set { id name } variants { normal reverse holo firstEdition } } }";
        let data: Data = self.graphql(query, json!({ "filters": filters, "page": page, "count": PAGE_SIZE }))?;
        Ok(data.cards)
    }

    /// Every set, with its series, release date and size, and whether TCGdex has any of
    /// its cards (some sets are listed with a size but no cards of their own: Radiant
    /// Collection's are in their parent sets). Asking for every set's card IDs to tell
    /// is one answer of about 400 KB, and the list is kept for a week.
    pub fn sets(&self) -> Result<Vec<Set>> {
        #[derive(Deserialize)]
        struct WithCards {
            #[serde(flatten)]
            set: Set,
            #[serde(default)]
            cards: Option<Vec<Value>>,
        }
        #[derive(Deserialize)]
        struct Data {
            sets: Vec<WithCards>,
        }
        let query = "{ sets { id name releaseDate serie { id name } cardCount { total official } cards { id } } }";
        let data: Data = self.graphql(query, json!({}))?;
        Ok(data.sets.into_iter().map(|w| Set { has_cards: w.cards.map(|c| !c.is_empty()), ..w.set }).collect())
    }
}

/// Escapes a path segment.
fn escape(s: &str) -> String {
    url::form_urlencoded::byte_serialize(s.as_bytes()).collect::<String>().replace('+', "%20")
}

/// A set.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Set {
    pub id: String,
    pub name: String,
    /// `YYYY-MM-DD`.
    pub release_date: Option<String>,
    pub serie: Option<Serie>,
    pub card_count: CardCount,
    /// Whether TCGdex has any of the set's cards (None: not known).
    pub has_cards: Option<bool>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Serie {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct CardCount {
    /// Every card in the set, secret rares included.
    pub total: usize,
    /// The number printed on the cards ("006/165").
    pub official: usize,
}

/// A card, as much of it as the answer carried: search results have no prices.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Card {
    /// `<set>-<number>`, e.g. "sv03.5-006".
    pub id: String,
    /// The number in the set, as printed: "006".
    pub local_id: String,
    pub name: String,
    /// The picture's address without its size and format: add "/high.webp".
    pub image: Option<String>,
    pub rarity: Option<String>,
    /// "Pokemon", "Trainer" or "Energy".
    pub category: Option<String>,
    pub hp: Option<i64>,
    pub types: Option<Vec<String>>,
    /// "Basic", "Stage1", "Stage2", ...
    pub stage: Option<String>,
    pub regulation_mark: Option<String>,
    pub illustrator: Option<String>,
    pub evolve_from: Option<String>,
    /// A Trainer's or special Energy's text.
    pub effect: Option<String>,
    /// "Supporter", "Item", "Stadium", "Tool".
    pub trainer_type: Option<String>,
    /// "Normal" or "Special".
    pub energy_type: Option<String>,
    pub abilities: Option<Vec<Ability>>,
    pub attacks: Option<Vec<Attack>>,
    pub set: SetRef,
    pub variants: Option<Variants>,
    pub pricing: Option<Pricing>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct SetRef {
    pub id: String,
    pub name: String,
}

/// Which printings the card comes in.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Variants {
    pub normal: bool,
    pub reverse: bool,
    pub holo: bool,
    pub first_edition: bool,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Ability {
    #[serde(rename = "type")]
    pub kind: Option<String>,
    pub name: String,
    pub effect: Option<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Attack {
    pub cost: Option<Vec<String>>,
    pub name: String,
    pub effect: Option<String>,
    /// A number or text such as "60+".
    pub damage: Option<Value>,
}

/// The card's market prices.
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct Pricing {
    /// TCGplayer, in USD: `unit` and `updated`, and an object per printing
    /// ("normal", "holofoil", "reverse-holofoil", "1stEditionHolofoil", ...) with its
    /// `marketPrice`, `midPrice`, `lowPrice` and `productId`.
    pub tcgplayer: Option<BTreeMap<String, Value>>,
}

impl Pricing {
    /// TCGplayer's market price (else its mid price) for each printing it prices, by
    /// TCGplayer's name for the printing.
    pub fn tcgplayer_usd(&self) -> HashMap<String, f64> {
        let Some(tp) = &self.tcgplayer else { return HashMap::new() };
        tp.iter()
            .filter_map(|(k, v)| {
                // A price of 0 is none.
                let price = |key: &str| v.get(key).and_then(Value::as_f64).filter(|p| *p > 0.0);
                Some((k.clone(), price("marketPrice").or_else(|| price("midPrice"))?))
            })
            .collect()
    }

    /// TCGplayer's product ID for the card, if it lists one.
    pub fn tcgplayer_id(&self) -> Option<i64> {
        self.tcgplayer.as_ref()?.values().find_map(|v| v.get("productId").and_then(Value::as_i64))
    }
}
