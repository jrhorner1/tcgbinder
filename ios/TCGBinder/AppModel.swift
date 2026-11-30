// The app's shared state: the core, whether it's open, and a counter screens reload on.

import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class AppModel {
  let core = Core()
  /// The game shown (one for now: Magic).
  let game = "mtg"
  private(set) var ready = false
  private(set) var failure: String?
  /// Bumped after changes that other screens should show.
  private(set) var revision = 0

  /// The path for one of the game's endpoints: gamePath("/cards?q=…").
  func gamePath(_ rest: String) -> String { "/api/games/\(game)\(rest)" }

  private var served = ""
  private var polling: Task<Void, Never>?

  /// Opens the core: first the chosen data folder's access (and its offloaded files).
  func start() async {
    ready = false
    await Task.detached { FolderAccess.restore() }.value
    failure = await core.open()
    ready = failure == nil
    revision += 1
    poll()
  }

  func changed() { revision += 1 }

  /// Every 15 seconds while the app is open: picks up changes another device or a
  /// background price check made (GET /api/status), and posts new price alerts.
  private func poll() {
    polling?.cancel()
    polling = Task { [weak self] in
      while !Task.isCancelled {
        guard let self else { return }
        struct Status: Decodable { let revision: JSONValue }
        if let s = try? await self.core.get("/api/status", as: Status.self) {
          let now = "\(s.revision)"
          if !self.served.isEmpty && now != self.served { self.revision += 1 }
          self.served = now
        }
        await self.notifyAlerts()
        try? await Task.sleep(for: .seconds(15))
      }
    }
  }

  /// Posts a notification for each watch that triggered since it was last told.
  func notifyAlerts() async {
    guard let watches = try? await core.get(gamePath("/watchlist"), as: [Watch].self) else { return }
    var told = Set(UserDefaults.standard.stringArray(forKey: "alertsTold") ?? [])
    for w in watches {
      guard let t = w.triggered else { continue }
      let id = "\(w.key)@\(t.date)"
      if told.contains(id) { continue }
      told.insert(id)
      let content = UNMutableNotificationContent()
      content.title = "Price alert"
      var body = "\(w.card.name) (\(finishName(w.finish))) is now \(usd(t.price))"
      if let b = w.baseline, b > 0 { body += ", from \(usd(b))" + (w.baseline_date.map { " on \($0)" } ?? "") }
      content.body = body + "."
      try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
    UserDefaults.standard.set(Array(told), forKey: "alertsTold")
  }
}
