// What the API sends (docs/web-api.md), as the app reads it. Fields the app doesn't
// show are left out; add them when a screen needs one.

import Foundation

struct Info: Decodable {
  let name: String
  let version: String
  let games: [GameInfo]?
}

/// The settings shared with the desktop app (GET and PUT /api/settings), those the
/// phone uses. Saving sends only these; the rest keep their values.
struct AppSettings: Codable, Equatable {
  /// system, light or dark.
  var theme = "system"
  var show_images = true
  /// The Value Over Time range Home shows first.
  var chart_range = "90D"
  /// main (the printed set) or all (every card the catalog lists).
  var set_completion = "main"
  /// daily, weekly or manual.
  var price_refresh = "daily"
  var default_condition = "NM"
  /// today or none.
  var default_date = "today"

  init() {}
  init(from d: Decoder) throws {
    let c = try d.container(keyedBy: CodingKeys.self)
    let base = AppSettings()
    theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? base.theme
    show_images = try c.decodeIfPresent(Bool.self, forKey: .show_images) ?? base.show_images
    chart_range = try c.decodeIfPresent(String.self, forKey: .chart_range) ?? base.chart_range
    set_completion = try c.decodeIfPresent(String.self, forKey: .set_completion) ?? base.set_completion
    price_refresh = try c.decodeIfPresent(String.self, forKey: .price_refresh) ?? base.price_refresh
    default_condition = try c.decodeIfPresent(String.self, forKey: .default_condition) ?? base.default_condition
    default_date = try c.decodeIfPresent(String.self, forKey: .default_date) ?? base.default_date
  }
}

/// The game's words where cards are added (GET /filters's addWords).
struct AddWords: Decodable {
  /// An example for the search box.
  var searchExample = ""
  /// Its free basic cards: "basic lands", "basic Energy".
  var basics = "basic cards"
  var cardsPerPack = 10
  /// A sealed product's usual contents, for the lot form.
  struct Preset: Decodable, Hashable { let label: String; let packs: Int; let per: Int; let extra: Int; let basics: Int }
  var presets: [Preset] = []
  /// A pasted list's example; "" when the game can't read one, so pasting isn't offered.
  var listExample = ""
  /// "Basic lands" for "basic lands".
  var basicsTitle: String { basics.prefix(1).uppercased() + basics.dropFirst() }
}

/// A game the app manages.
struct GameInfo: Decodable, Hashable, Identifiable {
  let id: String
  let name: String
  /// The back of its cards: a web address, the API's copy of a picture built in
  /// ("/api/…"), or "" for none.
  let cardBack: String
  /// Whether its cards can be scanned here.
  let scan: Bool
  enum CodingKeys: String, CodingKey { case id = "ID", name = "Name", cardBack = "CardBack", scan = "Scan" }
  init(from d: Decoder) throws {
    let c = try d.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    cardBack = try c.decodeIfPresent(String.self, forKey: .cardBack) ?? ""
    scan = try c.decodeIfPresent(Bool.self, forKey: .scan) ?? false
  }
}

struct Home: Decodable {
  let cards: Int
  let uniqueCards: Int
  let sets: Int
  let pricePaid: Double
  let marketValue: Double
  let canLoadHistory: Bool?
  /// The day price history was loaded, if it was.
  let historyLoaded: String?
  /// Watches whose alert went off.
  let alerts: [Watch]?
  let pricePaidUnknown: Int?
  let unpriced: Int?
  let realisedThisYear: Double?
  let hasSales: Bool?
  let bySet: [SetSummary]?
  let topCards: [CatalogCard]?
  let chart: Chart?
  let historyInfo: String?

  struct Point: Decodable, Identifiable { let date: String; let value: Double; var id: String { date } }
  struct Chart: Decodable {
    let range: String
    let from: String?
    let to: String?
    let marketValue: [Point]
    let pricePaid: [Point]
    let estimate: [Point]
  }
}

/// One set's part of the collection (Home's `bySet`).
struct SetSummary: Decodable, Identifiable {
  let Code: String
  let Name: String
  let Released: String?
  let Collected: Int
  let Size: Int
  let Cards: Int
  let UniqueCards: Int
  /// 0–1, or -1 when the set's size isn't known.
  let Completion: Double
  let MarketValue: Double
  var id: String { Code }
}

/// One purchase of a card: copies alike in everything but how many.
struct Purchase: Codable, Hashable {
  var finish: String
  var condition: String
  var quantity: Int
  var price_paid: Double
  var acquired_date: String
  var lot: String
  var tags: [String]
  /// One copy's market price (sent by the server; not sent back).
  var market: Double?

  enum CodingKeys: String, CodingKey { case finish, condition, quantity, price_paid, acquired_date, lot, tags, market }

  func encode(to e: Encoder) throws {
    var c = e.container(keyedBy: CodingKeys.self)
    try c.encode(finish, forKey: .finish)
    try c.encode(condition, forKey: .condition)
    try c.encode(quantity, forKey: .quantity)
    try c.encode(price_paid, forKey: .price_paid)
    try c.encode(acquired_date, forKey: .acquired_date)
    try c.encode(lot, forKey: .lot)
    try c.encode(tags, forKey: .tags)
  }
}

/// A card you own (GET /cards, GET /card).
struct Card: Decodable, Identifiable, Hashable {
  let key: String
  let id: String
  let name: String
  let set: String
  let set_name: String
  let collector_number: String
  let rarity: String
  let image_uri: String
  let type_line: String?
  let finishes: [String]
  let copy_count: Int
  let market_value: Double
  let price_paid: Double
  var purchases: [Purchase]
}

struct CardList: Decodable {
  let cards: [Card]
  let matched: Int
  let cardCount: Int
  let marketValue: Double
  let pricePaid: Double
}

struct OneCard: Decodable { let card: Card }

/// A catalog printing (a search result). Kept as it came, to send back when adding it.
struct CatalogCard: Codable, Identifiable, Hashable {
  let id: String
  let name: String
  let set: String
  let set_name: String
  let collector_number: String
  let image_uri: String
  let finishes: [String]
  let market: [String: Double]?
  /// The whole object, sent back with POST /cards.
  var raw: [String: JSONValue] = [:]

  enum CodingKeys: String, CodingKey { case id, name, set, set_name, collector_number, image_uri, finishes, market }

  /// Its key in the collection (which opens its page): the API's `key`, else its ID.
  var key: String { if case .string(let k)? = raw["key"] { k } else { id } }

  init(from d: Decoder) throws {
    let c = try d.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    set = try c.decode(String.self, forKey: .set)
    set_name = try c.decode(String.self, forKey: .set_name)
    collector_number = try c.decode(String.self, forKey: .collector_number)
    image_uri = try c.decodeIfPresent(String.self, forKey: .image_uri) ?? ""
    finishes = try c.decodeIfPresent([String].self, forKey: .finishes) ?? []
    market = try c.decodeIfPresent([String: Double].self, forKey: .market)
    raw = try [String: JSONValue](from: d)
  }

  func encode(to e: Encoder) throws { try raw.encode(to: e) }
}

struct SearchResults: Decodable {
  var cards: [CatalogCard]
  var owned: [Int]
  /// Where the next page starts; empty or absent on the last.
  var next: String?
}

/// A set in the catalog (GET /catalog/sets), for Browse.
struct CatalogSet: Decodable, Identifiable, Hashable {
  let code: String
  let name: String
  let released: String
  let cards: Int?
  var id: String { code }
}

struct DataFolder: Decodable {
  struct Conflict: Decodable, Identifiable { let game: String; let name: String; let kind: String; let cards: Int?; var id: String { name } }
  let path: String
  let isDefault: Bool
  let defaultPath: String
  let fixed: Bool
  let firstRun: Bool
  /// Copies a sync service kept when two devices saved at once.
  let conflicts: [Conflict]?
}

struct FolderContents: Decodable {
  struct Game: Decodable { let id: String; let cards: Int }
  let exists: Bool
  let writable: Bool
  let games: [Game]
}

/// Any JSON value, to pass objects through unchanged.
enum JSONValue: Codable, Hashable {
  case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

  init(from d: Decoder) throws {
    let c = try d.singleValueContainer()
    if c.decodeNil() { self = .null }
    else if let b = try? c.decode(Bool.self) { self = .bool(b) }
    else if let n = try? c.decode(Double.self) { self = .number(n) }
    else if let s = try? c.decode(String.self) { self = .string(s) }
    else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
    else { self = .object(try c.decode([String: JSONValue].self)) }
  }

  func encode(to e: Encoder) throws {
    var c = e.singleValueContainer()
    switch self {
    case .string(let s): try c.encode(s)
    case .number(let n): try c.encode(n)
    case .bool(let b): try c.encode(b)
    case .object(let o): try c.encode(o)
    case .array(let a): try c.encode(a)
    case .null: try c.encodeNil()
    }
  }
}

/// A lot: a bundle, box or other purchase of many cards at one price (GET /lots).
struct Lot: Decodable, Identifiable, Hashable {
  let id: String
  let name: String
  let acquired_date: String
  let total_paid: Double
  /// Left out when empty.
  let note: String?
  let open: Bool
  let split: String
  let count: JSONValue
  let entered: Int
  let copies: Int
  let cards: Int
  let expected: Int?
  let priceEach: Double?
  let marketValue: Double
}

/// What the collection's filters can choose from (GET /filters); the app uses some.
struct Filters: Decodable {
  struct Set: Decodable, Hashable { let Code: String; let Label: String }
  /// One of the game's own filters (Magic's Color, Pokémon's Type), by its name.
  struct GameFilter: Decodable, Hashable { let Name: String; let Options: [String] }
  struct Language: Decodable, Hashable { let code: String; let name: String }
  let sets: [Set]
  let rarities: [String]
  let finishes: [String]
  let conditions: [String]
  let tags: [String]
  let filters: [GameFilter]?
  let cardTypes: [String]?
  let languages: [Language]?
}

/// A list's totals (GET /lists).
struct ListSummary: Decodable, Identifiable, Hashable {
  let id: String
  let name: String
  let notes: String?
  let remove_owned: Bool?
  let entries: Int
  let cards: Int
  let owned: Int
  let missing: Int
  let marketValue: Double
  let missingCost: Double
}

/// One entry of a list (GET /lists?id=); `index` is its place in the list.
struct ListEntry: Decodable, Identifiable {
  let index: Int
  let card: CatalogCard
  let quantity: Int
  let any_printing: Bool
  let finish: String
  let owned: Int
  let price: Double?
  var id: Int { index }
}

/// A watched card (GET /watchlist, Home's alerts).
struct Watch: Decodable, Identifiable {
  struct Rule: Codable, Hashable { var kind: String; var value: Double }
  struct Triggered: Decodable { let date: String; let price: Double }
  let key: String
  let card: CatalogCard
  let finish: String
  let baseline: Double?
  let baseline_date: String?
  let rule: Rule
  let triggered: Triggered?
  let price: Double?
  let change: Double?
  let changePercent: Double?
  var id: String { key }
}
