// More: everything that isn't a tab of its own.

import SwiftUI

struct MoreView: View {
  var body: some View {
    NavigationStack {
      List {
        Section {
          NavigationLink { TagsView() } label: { Label("Tags", systemImage: "tag") }
          NavigationLink { TransferView() } label: { Label("Import & Export", systemImage: "arrow.up.arrow.down.square") }
        }
        Section { NavigationLink { SettingsView(inMore: true) } label: { Label("Settings", systemImage: "gearshape") } }
      }
      .navigationTitle("More")
    }
  }
}
