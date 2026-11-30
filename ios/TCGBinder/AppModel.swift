// The app's shared state: the core, whether it's open, and a counter screens reload on.

import Foundation
import Observation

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

  /// Opens the core: first the chosen data folder's access (and its offloaded files).
  func start() async {
    ready = false
    await Task.detached { FolderAccess.restore() }.value
    failure = await core.open()
    ready = failure == nil
    revision += 1
  }

  func changed() { revision += 1 }
}
