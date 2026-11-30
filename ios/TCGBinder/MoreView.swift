// More: everything that isn't a tab of its own.

import SwiftUI

struct MoreView: View {
  var body: some View {
    NavigationStack {
      List {
        Section {
          NavigationLink { ListsView() } label: { Label("Lists", systemImage: "list.bullet") }
          NavigationLink { WatchlistView() } label: { Label("Watchlist", systemImage: "bell") }
          NavigationLink { TagsView() } label: { Label("Tags", systemImage: "tag") }
          NavigationLink { TransferView() } label: { Label("Import & Export", systemImage: "arrow.up.arrow.down.square") }
        }
        Section {
          NavigationLink { SalesView() } label: { Label("Sales", systemImage: "dollarsign.circle") }
          NavigationLink { SealedView() } label: { Label("Sealed product", systemImage: "gift") }
          NavigationLink { BackupsView() } label: { Label("Backups", systemImage: "clock.arrow.circlepath") }
        }
        Section { NavigationLink { SettingsView(inMore: true) } label: { Label("Settings", systemImage: "gearshape") } }
      }
      .navigationTitle("More")
    }
  }
}
