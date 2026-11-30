// Home: what the collection holds, what it cost and what it's worth.

import SwiftUI

struct HomeView: View {
  @Environment(AppModel.self) private var model
  @State private var home: Home?
  @State private var folder: DataFolder?
  @State private var error: String?

  var body: some View {
    NavigationStack {
      List {
        if let folder, folder.firstRun, (home?.cards ?? 0) == 0 {
          Section {
            Text("Your collection is kept on this device. To share it with your other devices, choose the folder they use (in iCloud Drive, say) in Settings.")
            NavigationLink("Choose a folder…") { SettingsView(inMore: true) }
          } header: { Text("Welcome to TCG Binder") }
        }
        if let alerts = home?.alerts, !alerts.isEmpty {
          Section("Price alerts") {
            ForEach(alerts) { w in NavigationLink { WatchlistView() } label: { WatchRow(watch: w) } }
          }
        }
        if let home {
          Section {
            LabeledContent("Cards", value: home.cards.formatted())
            LabeledContent("Unique cards", value: home.uniqueCards.formatted())
            LabeledContent("Sets", value: home.sets.formatted())
          }
          Section {
            LabeledContent("Market value") { Text(usd(home.marketValue)).foregroundStyle(.blue) }
            LabeledContent("Price paid", value: usd(home.pricePaid))
            let gain = home.marketValue - home.pricePaid
            LabeledContent("Gain / loss") { Text((gain >= 0 ? "+" : "") + usd(gain)).foregroundStyle(gain >= 0 ? .green : .red) }
          }
        } else if let error {
          Text(error).foregroundStyle(.red)
        }
      }
      .navigationTitle("Magic: The Gathering")
      .refreshable { await load() }
      .task(id: model.revision) { await load() }
    }
  }

  private func load() async {
    do {
      home = try await model.core.get(model.gamePath("/home?range=90D"))
      folder = try? await model.core.get("/api/data-folder")
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}
