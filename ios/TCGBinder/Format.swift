// Showing money, finishes and counts as the desktop app does.

import Foundation

func usd(_ v: Double) -> String { v.formatted(.currency(code: "USD")) }

/// A finish as players say it, in either game.
func finishName(_ f: String) -> String {
  switch f {
  case "nonfoil", "normal": "Normal"
  case "foil": "Foil"
  case "etched": "Etched"
  case "holofoil": "Holo"
  case "reverse-holofoil": "Reverse Holo"
  case "1st-edition": "1st Edition"
  default: f.capitalized
  }
}

func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n.formatted()) \(n == 1 ? one : many)" }

/// The small picture for a card's usual one (a list row needs no more): Scryfall's
/// small one, or TCGdex's low one.
func smallImage(_ uri: String) -> URL? {
  URL(string: uri.replacingOccurrences(of: "/normal/", with: "/small/").replacingOccurrences(of: "/high.webp", with: "/low.webp"))
}

/// A day as the collection stores it (2026-11-29), in this device's time zone.
func localDate(_ d: Date) -> String {
  let f = DateFormatter()
  f.calendar = Calendar(identifier: .gregorian)
  f.locale = Locale(identifier: "en_US_POSIX")
  f.timeZone = .current
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: d)
}

/// The large picture for a card's usual one (a card filling the screen): Scryfall's
/// large one; TCGdex's usual one is already large.
func largeImage(_ uri: String) -> URL? { URL(string: uri.replacingOccurrences(of: "/normal/", with: "/large/")) }

/// The picture of a card's back face (double-faced cards); other cards have none, so
/// show `cardBack` instead.
func backImage(_ uri: String) -> URL? {
  guard uri.contains("/front/") else { return nil }
  return URL(string: uri.replacingOccurrences(of: "/front/", with: "/back/").replacingOccurrences(of: "/normal/", with: "/large/"))
}

/// The back of the game shown's cards (AppModel sets it for the game).
var cardBack: URL?
