// Settings → Data: where the collection is kept, and choosing another folder (in iCloud
// Drive, say, to share it with your other devices) with the Files app's folder picker.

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
        if let info { Section("About") { LabeledContent(info.name, value: info.version) } }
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
