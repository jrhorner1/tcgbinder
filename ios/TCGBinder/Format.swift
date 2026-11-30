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
