// Showing money, finishes and counts as the desktop app does.

import Foundation

func usd(_ v: Double) -> String { v.formatted(.currency(code: "USD")) }

func finishName(_ f: String) -> String {
  switch f {
  case "nonfoil": "Normal"
  case "foil": "Foil"
  case "etched": "Etched"
  default: f.capitalized
  }
}

func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n.formatted()) \(n == 1 ? one : many)" }

/// Scryfall's small image for its normal one (a list row needs no more).
func smallImage(_ uri: String) -> URL? { URL(string: uri.replacingOccurrences(of: "/normal/", with: "/small/")) }

/// A day as the collection stores it (2026-11-29), in this device's time zone.
func localDate(_ d: Date) -> String {
  let f = DateFormatter()
  f.calendar = Calendar(identifier: .gregorian)
  f.locale = Locale(identifier: "en_US_POSIX")
  f.timeZone = .current
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: d)
}

/// Scryfall's large image for its normal one (a card filling the screen).
func largeImage(_ uri: String) -> URL? { URL(string: uri.replacingOccurrences(of: "/normal/", with: "/large/")) }

/// The picture of a card's back face (double-faced cards); other cards have none, so
/// show `cardBack` instead.
func backImage(_ uri: String) -> URL? {
  guard uri.contains("/front/") else { return nil }
  return URL(string: uri.replacingOccurrences(of: "/front/", with: "/back/").replacingOccurrences(of: "/normal/", with: "/large/"))
}

/// The back of a Magic card, as Scryfall has it.
let cardBack = URL(string: "https://backs.scryfall.io/large/0/a/0aeebaf5-8c7d-4636-9e82-8c27447861f7.jpg")
let ciCheck: Int = "not a number"
