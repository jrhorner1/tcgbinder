// Import and export: a CSV from another app, a pasted card list or a collection file
// in (previewed first), and the collection out as a collection file, CSV or valuation
// report, saved to the app's Documents (shown in the Files app) and offered to share.

import SwiftUI
import UniformTypeIdentifiers

struct TransferView: View {
  @Environment(AppModel.self) private var model
  @State private var picking = false
  @State private var pasting = false
  @State private var preview: ImportSource?
  @State private var exported: URL?
  @State private var error: String?
  @State private var busy = false

  var body: some View {
    List {
      Section {
        Button("Choose a file…") { picking = true }
        if !model.words.listExample.isEmpty { Button("Paste a list of cards…") { pasting = true } }
      } header: { Text("Import") } footer: {
        Text("A CSV from another collection app (Manabox, Moxfield, Deckbox, EchoMTG; Collectr or TCGplayer for Pokémon…), a card list, or a TCG Binder collection file. You'll see what was found before anything is added.")
      }
      Section {
        Button("Collection file") { Task { await export("json") } }
        Button("CSV, for spreadsheets and other apps") { Task { await export("csv") } }
        Button("Valuation report") { Task { await export("report") } }
      } header: { Text("Export") } footer: {
        Text("Saved in Files → On My iPhone → TCG Binder. To export only some cards, filter them in Cards and choose Export there.")
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle("Import & Export")
    .disabled(busy)
    .overlay { if busy { ProgressView() } }
    .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .json, .data]) { result in
      switch result {
      case .success(let url):
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        if let data = try? Data(contentsOf: url) { preview = ImportSource(name: url.lastPathComponent, data: data) } else { error = "\(url.lastPathComponent) can't be read." }
      case .failure(let e): error = e.localizedDescription
      }
    }
    .sheet(isPresented: $pasting) { PasteSheet { text in preview = ImportSource(name: "Pasted list", data: Data(text.utf8)) } }
    .sheet(item: $preview) { source in ImportSheet(source: source) }
    .sheet(item: $exported) { url in ShareSheet(url: url) }
  }

  private func export(_ format: String) async {
    busy = true
    defer { busy = false }
    do { exported = try await saveExport(model: model, format: format, query: "") } catch { self.error = error.localizedDescription }
  }
}

/// Fetches an export and saves it in Documents, returning where.
@MainActor
func saveExport(model: AppModel, format: String, query: String) async throws -> URL {
  let data = try await model.core.request("GET", model.gamePath("/export?format=\(format)\(query.isEmpty ? "" : "&" + query)"))
  let ext = format == "report" ? "html" : format
  let name = format == "report" ? "TCG Binder valuation \(localDate(Date())).\(ext)" : "TCG Binder collection \(localDate(Date())).\(ext)"
  let url = Core.exportFolder.appendingPathComponent(name)
  try data.write(to: url, options: .atomic)
  return url
}

extension URL: @retroactive Identifiable { public var id: String { absoluteString } }

/// The system share sheet for a file.
struct ShareSheet: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
  func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct ImportSource: Identifiable {
  let id = UUID()
  let name: String
  let data: Data
}

/// Typing or pasting a card list.
struct PasteSheet: View {
  @Environment(\.dismiss) private var dismiss
  let done: (String) -> Void
  @State private var text = ""

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextEditor(text: $text).frame(minHeight: 260).font(.body.monospaced())
        } footer: { Text("One card a line: 4 Lightning Bolt (M11) 149, or just 4 Lightning Bolt. A foil can end in F.") }
      }
      .navigationTitle("Paste a list")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Next") { dismiss(); done(text) }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
  }
}

/// What an import found, then importing it (optionally into a lot, with tags).
struct ImportSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let source: ImportSource
  @State private var preview: Preview?
  @State private var lots: [Lot] = []
  @State private var lot = ""
  @State private var tags = ""
  @State private var result: String?
  @State private var error: String?

  struct Unmatched: Decodable, Hashable { let line: Int; let text: String }
  struct Preview: Decodable {
    let token: String; let format: String; let rows: Int; let cards: Int; let copies: Int
    let newCards: Int; let alreadyOwned: Int; let pricePaid: Double; let notes: [String]; let unmatched: [Unmatched]
  }

  var body: some View {
    NavigationStack {
      Form {
        if let result {
          Text(result).foregroundStyle(.green)
        } else if let p = preview {
          Section {
            LabeledContent("Format", value: p.format)
            LabeledContent("Rows read", value: p.rows.formatted())
            LabeledContent("Cards", value: "\(plural(p.copies, "copy", "copies")) of \(plural(p.cards, "card", "cards"))")
            LabeledContent("New to the collection", value: p.newCards.formatted())
            LabeledContent("Already owned", value: p.alreadyOwned.formatted())
            if p.pricePaid > 0 { LabeledContent("Price paid", value: usd(p.pricePaid)) }
          } header: { Text(source.name) }
          if !p.unmatched.isEmpty {
            Section("\(plural(p.unmatched.count, "row", "rows")) not found") {
              ForEach(p.unmatched, id: \.self) { u in Text("Line \(u.line): \(u.text)").font(.caption) }
            }
          }
          if !p.notes.isEmpty { Section("Notes") { ForEach(p.notes, id: \.self) { Text($0).font(.caption) } } }
          Section {
            if !lots.filter(\.open).isEmpty {
              Picker("Into a lot", selection: $lot) {
                Text("No").tag("")
                ForEach(lots.filter(\.open)) { Text("📦 \($0.name)").tag($0.id) }
              }
            }
            TextField("Tags for every card (comma between)", text: $tags).textInputAutocapitalization(.never)
          } footer: { Text("A backup is taken first, so an import can be undone in Backups.") }
        } else if error == nil {
          HStack { ProgressView(); Text("Reading \(source.name)…") }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle("Import")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(result == nil ? "Cancel" : "Done") { dismiss() } }
        if result == nil, let p = preview, p.copies > 0 {
          ToolbarItem(placement: .confirmationAction) { Button("Import") { Task { await commit(p) } } }
        }
      }
      .task {
        lots = (try? await model.core.get(model.gamePath("/lots"), as: [Lot].self)) ?? []
        do {
          preview = try JSONDecoder().decode(Preview.self, from: try await model.core.request("POST", model.gamePath("/import?preview=1"), body: source.data))
        } catch { self.error = error.localizedDescription }
      }
    }
  }

  private func commit(_ p: Preview) async {
    struct Body: Encodable { let token: String; let lot: String?; let tags: [String] }
    struct Reply: Decodable { let summary: String }
    let tagList = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    do {
      let r = try await model.core.send("POST", model.gamePath("/import/commit"), Body(token: p.token, lot: lot.isEmpty ? nil : lot, tags: tagList), as: Reply.self)
      result = r.summary
      model.changed()
    } catch { self.error = error.localizedDescription }
  }
}
