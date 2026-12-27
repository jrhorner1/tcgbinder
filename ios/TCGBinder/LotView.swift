// One lot: what it cost and is worth, its cards, and adding to it (new cards, or cards
// you own from a pasted list), finishing it, changing or deleting it.

import SwiftUI

struct LotView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let id: String
  @State private var lot: Lot?
  @State private var cards: [Card] = []
  @State private var error: String?
  @State private var message: String?
  @State private var adding = false
  @State private var pasting = false
  @State private var editing = false
  @State private var deleting = false

  struct One: Decodable { let lot: Lot; let cards: [Card] }

  var body: some View {
    List {
      if let lot {
        Section {
          LabeledContent("Paid", value: usd(lot.total_paid))
          LabeledContent("Worth now") { Text(usd(lot.marketValue)).foregroundStyle(.blue) }
          LabeledContent("Cards", value: lot.progress)
          if let each = lot.priceEach { LabeledContent("Each", value: usd(each)) }
          LabeledContent("Bought", value: lot.acquired_date)
          if let note = lot.note, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
          if let message { Text(message).foregroundStyle(.green) }
        }
        if lot.open {
          Section {
            Button("Add cards to it…") { adding = true }
            if !model.words.listExample.isEmpty { Button("Put cards I own in it…") { pasting = true } }
            Button("Finish the lot") { Task { await setOpen(false) } }
          } footer: { Text("Finishing shares the price among its cards.") }
        } else {
          Section { Button("Continue adding to it") { Task { await setOpen(true) } } }
        }
        Section(plural(cards.count, "card", "cards")) {
          ForEach(cards) { c in NavigationLink(value: c.key) { CardRow(card: c) } }
            .onDelete { rows in Task { await takeOut(rows) } }
        }
      } else if let error {
        Text(error).foregroundStyle(.red)
      } else {
        ProgressView()
      }
    }
    .navigationTitle(lot.map { "📦 \($0.name)" } ?? "")
    .navigationBarTitleDisplayMode(.inline)
    .navigationDestination(for: String.self) { key in CardView(key: key) }
    .toolbar {
      Menu {
        Button("Change…") { editing = true }
        Button("Delete the lot…", role: .destructive) { deleting = true }
      } label: { Label("More", systemImage: "ellipsis.circle") }
    }
    .sheet(isPresented: $adding) { AddView(lot: lot) }
    .sheet(isPresented: $pasting) { if let lot { LotListSheet(lot: lot) } }
    .sheet(isPresented: $editing) { if let lot { LotForm(lot: lot) } }
    .confirmationDialog("Delete \(lot?.name ?? "the lot")?", isPresented: $deleting, titleVisibility: .visible) {
      Button("Delete it, keep its cards") { Task { await delete(keep: true) } }
      Button("Delete it and its cards", role: .destructive) { Task { await delete(keep: false) } }
    } message: { Text("Kept cards stay at the price the lot gave them. A backup is taken first.") }
    .task(id: model.revision) { await load() }
  }

  private func load() async {
    do {
      let one = try await model.core.get(model.gamePath("/lots?id=\(q(id))"), as: One.self)
      lot = one.lot
      cards = one.cards
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  private func setOpen(_ open: Bool) async {
    struct Reply: Decodable {
      struct Short: Decodable { let entered: Int; let expected: Int }
      struct Outcome: Decodable { let paid: Double; let marketValue: Double; let percent: Double? }
      let short: Short?
      let outcome: Outcome?
    }
    do {
      let r = try await model.core.send("PUT", model.gamePath("/lots?id=\(q(id))"), ["open": open], as: Reply.self)
      if !open {
        var parts: [String] = []
        if let o = r.outcome { parts.append("You paid \(usd(o.paid)) for cards worth \(usd(o.marketValue)) now.") }
        if let s = r.short { parts.append("It was finished with \(s.entered) of \(s.expected) cards.") }
        message = parts.isEmpty ? "Finished." : parts.joined(separator: " ")
      } else {
        message = nil
      }
      model.changed()
    } catch { self.error = error.localizedDescription }
  }

  private func takeOut(_ rows: IndexSet) async {
    for i in rows {
      do { _ = try await model.core.request("DELETE", model.gamePath("/lots/cards?id=\(q(id))&key=\(q(cards[i].key))")) } catch { self.error = error.localizedDescription }
    }
    model.changed()
  }

  private func delete(keep: Bool) async {
    do {
      _ = try await model.core.request("DELETE", model.gamePath("/lots?id=\(q(id))&cards=\(keep ? "keep" : "remove")"))
      model.changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

/// Putting cards you already own into a lot from a pasted list (a product's contents).
/// Copies already in a lot are never taken. What's missing can be imported as new cards.
struct LotListSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let lot: Lot
  @State private var text = ""
  @State private var preview: Match?
  @State private var error: String?
  @State private var done: String?
  /// The missing lines were imported (the button goes, so they aren't added twice).
  @State private var imported = false

  struct Found: Decodable, Hashable { let set: String; let number: String; let finish: String; let quantity: Int }
  struct Line: Decodable, Identifiable {
    let line: Int; let text: String; let name: String; let wanted: Int; let found: [Found]; let inLots: Int; let missing: String
    var id: Int { line }
    var have: Int { found.reduce(0) { $0 + $1.quantity } }
  }
  struct Match: Decodable { let lines: [Line]; let found: Int; let missing: String; let moved: Int? }

  var body: some View {
    NavigationStack {
      Form {
        if let preview {
          Section {
            ForEach(preview.lines) { l in
              VStack(alignment: .leading, spacing: 2) {
                Text(l.text).lineLimit(1)
                Text(lineSays(l)).font(.caption).foregroundStyle(l.have >= l.wanted ? .green : .orange)
              }
            }
          } header: { Text("\(plural(preview.found, "copy", "copies")) found") }
          Section {
            if preview.found > 0 && preview.moved == nil {
              Button("Put \(plural(preview.found, "card", "cards")) in \(lot.name)") { Task { await run(apply: true) } }
            }
            if !preview.missing.isEmpty && !imported {
              Button("Add the cards not found as new…") { Task { await importMissing(preview.missing) } }
            }
            Button("Change the list") { self.preview = nil; imported = false }
          }
        } else {
          Section {
            TextEditor(text: $text).frame(minHeight: 220).font(.body.monospaced())
          } header: { Text("One card a line") } footer: {
            Text("e.g. 4 Shock (M19) 156, or 1 Lathliss, Dragon Queen [M19] F. Only copies in no lot are taken.")
          }
          Section { Button("Find them") { Task { await run(apply: false) } }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
        }
        if let done { Text(done).foregroundStyle(.green) }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle("Cards I own")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
  }

  private func lineSays(_ l: Line) -> String {
    var s = "\(l.have) of \(l.wanted) found"
    if !l.found.isEmpty { s += " (" + l.found.map { "\($0.set.uppercased()) \($0.number) \(finishName($0.finish)) ×\($0.quantity)" }.joined(separator: ", ") + ")" }
    if l.inLots > 0 { s += "; \(l.inLots) already in lots" }
    return s
  }

  private func run(apply: Bool) async {
    struct Body: Encodable { let list: String; let apply: Bool }
    do {
      let r = try await model.core.send("POST", model.gamePath("/lots/list?id=\(q(lot.id))"), Body(list: text, apply: apply), as: Match.self)
      preview = r
      if let moved = r.moved { done = "Put \(plural(moved, "copy", "copies")) in \(lot.name)."; model.changed() }
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  /// Imports the lines not found as new cards in the lot (preview, then commit).
  private func importMissing(_ missing: String) async {
    struct Preview: Decodable { let token: String; let copies: Int }
    struct Commit: Encodable { let token: String; let lot: String }
    do {
      let p = try JSONDecoder().decode(Preview.self, from: try await model.core.request("POST", model.gamePath("/import?preview=1"), body: Data(missing.utf8)))
      try await model.core.send("POST", model.gamePath("/import/commit"), Commit(token: p.token, lot: lot.id))
      done = "Added \(plural(p.copies, "new copy", "new copies")) to \(lot.name)."
      imported = true
      model.changed()
    } catch { self.error = error.localizedDescription }
  }
}
