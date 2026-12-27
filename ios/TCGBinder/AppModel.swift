// The app's shared state: the core, whether it's open, and a counter screens reload on.

import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class AppModel {
  let core = Core()
  /// The game shown, kept between launches.
  private(set) var game = UserDefaults.standard.string(forKey: "game") ?? "mtg"
  /// The games the app manages, once open.
  private(set) var games: [GameInfo] = []
  /// The game shown's words where cards are added.
  private(set) var words = AddWords()
  /// The settings shared with the desktop app.
  private(set) var settings = AppSettings()
  /// Whether the game shown's cards can be scanned.
  var canScan: Bool { games.first { $0.id == game }?.scan ?? false }
  /// The game shown's name.
  var gameName: String { games.first { $0.id == game }?.name ?? "TCG Binder" }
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
    if failure == nil {
      await loadGames()
      await loadSettings()
    }
    ready = failure == nil
    revision += 1
    poll()
  }

  func changed() { revision += 1 }

  /// Saves changed settings (shown at once; put back if they can't be saved).
  func save(_ new: AppSettings) async {
    let was = settings
    settings = new
    struct Answer: Decodable { let settings: AppSettings }
    do { settings = try await core.send("PUT", "/api/settings", new, as: Answer.self).settings } catch { settings = was }
  }

  private func loadSettings() async {
    struct Answer: Decodable { let settings: AppSettings }
    if let a = try? await core.get("/api/settings", as: Answer.self) { settings = a.settings }
  }

  /// Shows another game.
  func show(game id: String) async {
    guard id != game else { return }
    game = id
    UserDefaults.standard.set(id, forKey: "game")
    await loadCardBack()
    await loadWords()
    revision += 1
  }

  /// The games, keeping the one shown if it's still there.
  private func loadGames() async {
    guard let info = try? await core.get("/api/info", as: Info.self) else { return }
    games = info.games ?? []
    if let first = games.first, !games.contains(where: { $0.id == game }) { game = first.id }
    await loadCardBack()
    await loadWords()
  }

  private func loadWords() async {
    struct Answer: Decodable { let addWords: AddWords? }
    words = (try? await core.get(gamePath("/filters"), as: Answer.self))?.addWords ?? AddWords()
  }

  /// Points `cardBack` at the game's card back. A picture built into the core is saved
  /// to the caches folder first, so it loads like any other.
  private func loadCardBack() async {
    let back = games.first { $0.id == game }?.cardBack ?? ""
    guard back.hasPrefix("/") else { cardBack = URL(string: back); return }
    let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("card-back-\(game)")
    if let data = try? await core.request("GET", back) { try? data.write(to: file, options: .atomic) }
    cardBack = FileManager.default.fileExists(atPath: file.path) ? file : nil
  }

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
