// More: everything that isn't a tab of its own.

import SwiftUI

struct MoreView: View {
  var body: some View {
    NavigationStack {
      List {
        Section { NavigationLink { SettingsView(inMore: true) } label: { Label("Settings", systemImage: "gearshape") } }
      }
      .navigationTitle("More")
    }
  }
}
