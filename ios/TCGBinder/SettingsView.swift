// Settings: appearance, the collection's and prices' choices, defaults for adding cards
// (shared with the desktop app, as settings.json in the data folder), and Data: where
// the collection is kept, and choosing another folder (in iCloud Drive, say, to share
// it with your other devices) with the Files app's folder picker.

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  /// Shown inside More's navigation, so it needs no stack of its own.
  var inMore = false
  @State private var folder: DataFolder?
  @State private var info: Info?
  @State private var picking = false
  @State private var pending: Pending?
  @State private var message: String?
  @State private var busy = false
  @State private var refreshing = false
  @State private var refreshed: String?

  /// A folder chosen, waiting on what to do with it.
  struct Pending: Identifiable {
    let id = UUID()
    /// "" for the folder on this device.
    let path: String
    let shown: String
    let bookmark: Data?
    let contents: FolderContents
  }

  var body: some View {
    if inMore { form } else { NavigationStack { form } }
  }

  private var form: some View {
      Form {
        Section("Appearance") {
          Picker("Appearance", selection: setting(\.theme)) {
            Text("System").tag("system")
            Text("Light").tag("light")
            Text("Dark").tag("dark")
          }
          .pickerStyle(.segmented)
          Toggle("Show pictures in lists", isOn: setting(\.show_images))
        }
        Section {
          Picker("Value chart starts at", selection: setting(\.chart_range)) {
            ForEach(["30D", "90D", "1Y", "All"], id: \.self) { Text($0).tag($0) }
          }
          Picker("Set completion counts", selection: setting(\.set_completion)) {
            Text("The printed set").tag("main")
            Text("Every card").tag("all")
          }
        } header: { Text("Collection") } footer: {
          Text("The printed set is the cards numbered up to the number printed on them (e.g. 280); every card adds the variants and extras.")
        }
        Section {
          Picker("Update prices", selection: setting(\.price_refresh)) {
            Text("Daily").tag("daily")
            Text("Weekly").tag("weekly")
            Text("Only when I ask").tag("manual")
          }
          Button(refreshing ? "Refreshing prices…" : "Refresh prices now") { Task { await refreshPrices() } }
            .disabled(refreshing)
          if let refreshed { Text(refreshed).foregroundStyle(.secondary) }
        } header: { Text("Prices") } footer: {
          Text("Prices are checked while the app is open. Refreshing asks for every card's price, so a large Pokémon collection takes a few minutes.")
        }
        Section("Adding cards") {
          Picker("Condition", selection: setting(\.default_condition)) {
            ForEach(["NM", "LP", "MP", "HP", "DMG"], id: \.self) { Text($0).tag($0) }
          }
          Picker("Acquired date", selection: setting(\.default_date)) {
            Text("Today").tag("today")
            Text("Leave empty").tag("none")
          }
        }
        Section {
          if let folder {
            Text(folder.path).font(.caption.monospaced()).textSelection(.enabled)
            if folder.fixed {
              Text("Set when TCG Binder was started.").foregroundStyle(.secondary)
            } else {
              Button("Choose a folder…") { picking = true }
              if !folder.isDefault { Button("Use the folder on this device") { Task { await inspect(path: "", shown: folder.defaultPath, bookmark: nil) } } }
            }
          }
          if let message { Text(message).foregroundStyle(.red) }
        } header: { Text("Data") } footer: {
          Text("Your collections, price history and backups are kept in this folder. Choose a folder in iCloud Drive to share them with your other devices: on a computer, choose the same folder in its Settings.")
        }
        Section {
          if let info { LabeledContent(info.name, value: info.version) }
        } header: { Text("About") } footer: {
          VStack(alignment: .leading, spacing: 8) {
            Text("TCG Binder is unofficial Fan Content permitted under the Fan Content Policy. Not approved/endorsed by Wizards. Portions of the materials used are property of Wizards of the Coast. ©Wizards of the Coast LLC.")
            Text("It is not made, approved or endorsed by Nintendo, The Pokémon Company, Scryfall, TCGdex or MTGJSON. Pokémon and its card art belong to their owners.")
            Text("Magic card data, pictures and prices come from Scryfall, and past prices from MTGJSON. Pokémon card data, pictures and prices come from TCGdex.")
          }
        }
      }
      .navigationTitle("Settings")
      .disabled(busy)
      .overlay { if busy { ProgressView() } }
      .task(id: model.revision) {
        folder = try? await model.core.get("/api/data-folder")
        info = try? await model.core.get("/api/info")
      }
      .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
        switch result {
        case .success(let url): Task { await chosen(url) }
        case .failure(let e): message = e.localizedDescription
        }
      }
      .confirmationDialog(pending.map(title) ?? "", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { p in
        if p.contents.games.isEmpty {
          Button("Move my collection there") { Task { await use(p, mode: "move") } }
          Button("Start fresh there") { Task { await use(p, mode: "use") } }
        } else {
          Button("Use it") { Task { await use(p, mode: "use") } }
        }
        Button("Cancel", role: .cancel) {}
      } message: { p in
        Text(p.contents.games.isEmpty
          ? "Moving takes your cards, price history and backups along."
          : "It has a collection of \(plural(p.contents.games.reduce(0) { $0 + $1.cards }, "unique card", "unique cards")). Your current collection stays where it is.")
      }
  }

  /// Refreshes the game shown's prices now.
  private func refreshPrices() async {
    struct Answer: Decodable { let updated: Int? }
    refreshing = true
    defer { refreshing = false }
    do {
      let a = try await model.core.send("POST", model.gamePath("/refresh"), [String: String](), as: Answer.self)
      refreshed = "Updated \(plural(a.updated ?? 0, "card", "cards"))."
      model.changed()
    } catch { refreshed = error.localizedDescription }
  }

  /// One setting, saved as soon as it changes.
  private func setting<T>(_ key: WritableKeyPath<AppSettings, T>) -> Binding<T> {
    Binding(get: { model.settings[keyPath: key] }, set: { value in
      var changed = model.settings
      changed[keyPath: key] = value
      Task { await model.save(changed) }
    })
  }

  private func title(_ p: Pending) -> String { p.contents.games.isEmpty ? "Move your collection to \(p.shown)?" : "Use the collection in \(p.shown)?" }

  /// The picker returned a folder: keep access to it, bring its files down, look inside.
  private func chosen(_ url: URL) async {
    busy = true
    defer { busy = false }
    do {
      let bookmark = try FolderAccess.begin(url)
      _ = await Task.detached { FolderAccess.download(url, timeout: 60) }.value
      await inspect(path: url.path, shown: url.lastPathComponent, bookmark: bookmark)
    } catch { message = error.localizedDescription }
  }

  private func inspect(path: String, shown: String, bookmark: Data?) async {
    struct Body: Encodable { let path: String }
    do {
      let contents = try await model.core.send("POST", "/api/data-folder/inspect", Body(path: path.isEmpty ? folder?.defaultPath ?? "" : path), as: FolderContents.self)
      guard contents.writable else { message = "TCG Binder can't save to \(shown). Choose another folder."; return }
      pending = Pending(path: path, shown: shown, bookmark: bookmark, contents: contents)
      message = nil
    } catch { message = error.localizedDescription }
  }

  /// Switches to the folder, then reopens the collection from there.
  private func use(_ p: Pending, mode: String) async {
    struct Body: Encodable { let path: String; let mode: String }
    busy = true
    defer { busy = false }
    do {
      try await model.core.send("POST", "/api/data-folder", Body(path: p.path, mode: mode))
      FolderAccess.remember(p.bookmark)
      await model.start()
    } catch { message = error.localizedDescription }
  }
}
