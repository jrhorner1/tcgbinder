// TCG Binder for iPhone and iPad: SwiftUI screens over the Rust core.

import SwiftUI

@main
struct TCGBinderApp: App {
  @State private var model = AppModel()

  var body: some Scene {
    WindowGroup {
      Group {
        if model.ready {
          TabView {
            Tab("Home", systemImage: "house") { HomeView() }
            Tab("Cards", systemImage: "rectangle.stack") { CardsView() }
            Tab("Lists", systemImage: "list.bullet") { NavigationStack { ListsView() } }
            Tab("More", systemImage: "ellipsis") { MoreView() }
            Tab("Search", systemImage: "magnifyingglass", role: .search) { SearchView() }
          }
          // Another game starts every tab afresh.
          .id(model.game)
        } else if let failure = model.failure {
          ContentUnavailableView {
            Label("TCG Binder can't start", systemImage: "exclamationmark.triangle")
          } description: {
            Text(failure)
          } actions: {
            Button("Try again") { Task { await model.start() } }
            Button("Use the folder on this device") {
              FolderAccess.remember(nil)
              Task { await model.start() }
            }
          }
        } else {
          ProgressView("Opening your collection…")
        }
      }
      .environment(model)
      .preferredColorScheme(model.settings.theme == "light" ? .light : model.settings.theme == "dark" ? .dark : nil)
      .task { await model.start() }
    }
  }
}
