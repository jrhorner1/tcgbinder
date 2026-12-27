// Lists: cards you want (a deck to build, a set to finish, a trade binder), with what
// you already own and what the rest would cost.

import SwiftUI

struct ListsView: View {
  @Environment(AppModel.self) private var model
  @State private var lists: [ListSummary] = []
  @State private var creating = false
  @State private var error: String?

  var body: some View {
    List {
      ForEach(lists) { l in
        NavigationLink { ListView(id: l.id) } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(l.name).font(.body.weight(.medium))
            Text("\(l.owned) of \(plural(l.cards, "card", "cards")) owned · \(usd(l.missingCost)) to finish").font(.caption).foregroundStyle(.secondary)
          }
        }
        .swipeActions { Button("Delete", role: .destructive) { Task { await delete(l) } } }
      }
      if lists.isEmpty && error == nil { Text("A list is cards you want: a deck to build, a set to finish. It shows which you own.").foregroundStyle(.secondary) }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle("Lists")
    .toolbar { Button { creating = true } label: { Label("New list", systemImage: "plus") } }
    .sheet(isPresented: $creating) { ListForm(list: nil) }
    .task(id: model.revision) { await load() }
  }

  private func load() async {
    do { lists = try await model.core.get(model.gamePath("/lists")); error = nil } catch { self.error = error.localizedDescription }
  }

  private func delete(_ l: ListSummary) async {
    do { _ = try await model.core.request("DELETE", model.gamePath("/lists?id=\(q(l.id))")); model.changed() } catch { self.error = error.localizedDescription }
  }
}

/// A new list, or renaming one.
struct ListForm: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let list: ListSummary?
  @State private var name = ""
  @State private var notes = ""
  @State private var removeOwned = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        TextField("Name (e.g. Mono-red burn)", text: $name)
        TextField("Notes", text: $notes, axis: .vertical)
        Toggle("Take cards off once I own them", isOn: $removeOwned)
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(list == nil ? "New list" : "Change the list")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) }
      }
      .onAppear { if let list { name = list.name; notes = list.notes ?? ""; removeOwned = list.remove_owned ?? false } }
    }
  }

  private func save() async {
    let body: [String: JSONValue] = ["name": .string(name.trimmingCharacters(in: .whitespaces)), "notes": .string(notes), "remove_owned": .bool(removeOwned)]
    do {
      if let list { try await model.core.send("PUT", model.gamePath("/lists?id=\(q(list.id))"), body) } else { try await model.core.send("POST", model.gamePath("/lists"), body) }
      model.changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

/// One list: its cards, what's owned, and adding, changing and exporting.
struct ListView: View {
  @Environment(AppModel.self) private var model
  let id: String
  @State private var summary: ListSummary?
  @State private var entries: [ListEntry] = []
  @State private var text = ""
  @State private var missingOnly = false
  @State private var sort = ""
  @State private var editing: ListEntry?
  @State private var adding = false
  @State private var pasting = false
  @State private var renaming = false
  @State private var exported: URL?
  @State private var buying: CatalogCard?
  @State private var error: String?
  /// What the last paste did (kept when the list reloads).
  @State private var notice: String?

  struct One: Decodable { let list: ListSummary; let entries: [ListEntry] }

  var body: some View {
    List {
      if let s = summary {
        Section {
          LabeledContent("Owned", value: "\(s.owned) of \(plural(s.cards, "card", "cards"))")
          LabeledContent("To finish it", value: "\(plural(s.missing, "card", "cards")) · \(usd(s.missingCost))")
          if let n = s.notes, !n.isEmpty { Text(n).foregroundStyle(.secondary) }
          if let notice { Text(notice).foregroundStyle(.secondary) }
          Toggle("Only the cards I'm missing", isOn: $missingOnly)
        }
      }
      Section {
        ForEach(entries) { e in
          NavigationLink { CardView(key: e.card.id) } label: { EntryRow(entry: e) }
            .swipeActions {
              Button("Remove", role: .destructive) { Task { await change([["index": .number(Double(e.index)), "remove": .bool(true)]]) } }
              Button("Change…") { editing = e }.tint(.gray)
              if min(e.owned, e.quantity) < e.quantity { Button("Add…") { buying = e.card }.tint(.blue) }
            }
            .contextMenu {
              Button("Change…", systemImage: "pencil") { editing = e }
              if min(e.owned, e.quantity) < e.quantity { Button("Add to the collection…", systemImage: "plus") { buying = e.card } }
              Button("Remove from the list", systemImage: "trash", role: .destructive) { Task { await change([["index": .number(Double(e.index)), "remove": .bool(true)]]) } }
            }
        }
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle(summary?.name ?? "")
    .searchable(text: $text, prompt: "Name, set or number")
    .toolbar {
      Menu {
        Button("Add cards…") { adding = true }
        if !model.words.listExample.isEmpty { Button("Paste a list…") { pasting = true } }
        Picker("Order", selection: $sort) {
          Text("The list's order").tag(""); Text("Name").tag("name"); Text("Set").tag("set"); Text("Price").tag("price"); Text("Value").tag("value")
        }
        Button("Export as text") { Task { await export() } }
        Button("Change…") { renaming = true }
      } label: { Label("More", systemImage: "ellipsis.circle") }
    }
    .sheet(item: $editing) { e in EntrySheet(entry: e) { changes in Task { await change(changes) } } }
    .sheet(isPresented: $adding) { AddView(listID: id) }
    .sheet(isPresented: $pasting) { PasteSheet { text in Task { await paste(text) } } }
    .sheet(isPresented: $renaming) { if let s = summary { ListForm(list: s) } }
    .sheet(item: $exported) { url in ShareSheet(url: url) }
    .sheet(item: $buying) { c in AddSheet(card: c, lot: nil) { _ in } }
    .task(id: "\(model.revision)|\(text)|\(missingOnly)|\(sort)") { await load() }
  }

  private func load() async {
    var query = "id=\(q(id))&q=\(q(text))"
    if missingOnly { query += "&owned=missing" }
    if !sort.isEmpty { query += "&sort=\(sort)&dir=\(sort == "price" || sort == "value" ? "desc" : "asc")" }
    do {
      let one = try await model.core.get(model.gamePath("/lists?\(query)"), as: One.self)
      summary = one.list
      entries = one.entries
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  private func change(_ changes: [[String: JSONValue]]) async {
    do {
      try await model.core.send("PUT", model.gamePath("/lists/entries?id=\(q(id))"), ["changes": JSONValue.array(changes.map { .object($0) })])
      model.changed()
    } catch { self.error = error.localizedDescription }
  }

  private func paste(_ text: String) async {
    struct Unmatched: Decodable { let text: String }
    struct Reply: Decodable { let added: Int; let unmatched: [Unmatched]? }
    do {
      let r = try JSONDecoder().decode(Reply.self, from: try await model.core.request("POST", model.gamePath("/lists/import?id=\(q(id))"), body: Data(text.utf8)))
      let missed = r.unmatched ?? []
      notice = "Added \(plural(r.added, "card", "cards"))." + (missed.isEmpty ? "" : " Not found: " + missed.map(\.text).joined(separator: ", ") + ".")
      model.changed()
    } catch { self.error = error.localizedDescription }
  }

  private func export() async {
    do {
      let data = try await model.core.request("GET", model.gamePath("/lists/export?id=\(q(id))"))
      let url = Core.exportFolder.appendingPathComponent("\(summary?.name ?? "list").txt")
      try data.write(to: url, options: .atomic)
      exported = url
    } catch { self.error = error.localizedDescription }
  }
}

struct EntryRow: View {
  let entry: ListEntry

  var body: some View {
    let have = min(entry.owned, entry.quantity)
    HStack(spacing: 12) {
      Thumb(uri: entry.card.image_uri)
      VStack(alignment: .leading, spacing: 2) {
        Text(entry.card.name).foregroundStyle(.primary).lineLimit(1)
        Text(entry.any_printing ? "any printing" : "\(entry.card.set.uppercased()) \(entry.card.collector_number)" + (entry.finish.isEmpty ? "" : " · \(finishName(entry.finish))"))
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        Text("\(have) / \(entry.quantity)").font(.callout.monospacedDigit()).foregroundStyle(have >= entry.quantity ? .green : .orange)
        if let p = entry.price { Text(usd(p)).font(.caption).foregroundStyle(.secondary) }
      }
    }
  }
}

/// Changing one entry: how many wanted, which finish, whether any printing counts.
struct EntrySheet: View {
  @Environment(\.dismiss) private var dismiss
  let entry: ListEntry
  let save: ([[String: JSONValue]]) -> Void
  @State private var quantity = 1
  @State private var finish = ""
  @State private var any = false

  var body: some View {
    NavigationStack {
      Form {
        Stepper("Wanted: \(quantity)", value: $quantity, in: 1...999)
        Picker("Finish", selection: $finish) {
          Text("Any").tag("")
          ForEach(entry.card.finishes.isEmpty ? ["nonfoil"] : entry.card.finishes, id: \.self) { Text(finishName($0)).tag($0) }
        }
        Toggle("Any printing counts", isOn: $any)
        Section { Button("Remove from the list", role: .destructive) { save([["index": .number(Double(entry.index)), "remove": .bool(true)]]); dismiss() } }
      }
      .navigationTitle(entry.card.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            save([["index": .number(Double(entry.index)), "quantity": .number(Double(quantity)), "finish": .string(finish), "any_printing": .bool(any)]])
            dismiss()
          }
        }
      }
      .onAppear { quantity = entry.quantity; finish = entry.finish; any = entry.any_printing }
    }
    .presentationDetents([.medium])
  }
}

/// Adding a catalog card to a list.
struct AddToListSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let card: CatalogCard
  var listID: String? = nil
  let done: (String) -> Void
  @State private var lists: [ListSummary] = []
  @State private var chosen = ""
  @State private var quantity = 1
  @State private var finish = ""
  @State private var any = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        if listID == nil {
          Picker("List", selection: $chosen) {
            Text("Choose…").tag("")
            ForEach(lists) { Text($0.name).tag($0.id) }
          }
        }
        Stepper("Wanted: \(quantity)", value: $quantity, in: 1...999)
        Picker("Finish", selection: $finish) {
          Text("Any").tag("")
          ForEach(card.finishes.isEmpty ? ["nonfoil"] : card.finishes, id: \.self) { Text(finishName($0)).tag($0) }
        }
        Toggle("Any printing counts", isOn: $any)
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(card.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Add") { Task { await add() } }.disabled((listID ?? chosen).isEmpty) }
      }
      .task { if listID == nil { lists = (try? await model.core.get(model.gamePath("/lists"), as: [ListSummary].self)) ?? [] } }
    }
    .presentationDetents([.medium])
  }

  private func add() async {
    struct Body: Encodable { let card: CatalogCard; let quantity: Int; let any_printing: Bool; let finish: String }
    let id = listID ?? chosen
    do {
      try await model.core.send("POST", model.gamePath("/lists/entries?id=\(q(id))"), Body(card: card, quantity: quantity, any_printing: any, finish: finish))
      model.changed()
      done("Added \(card.name) to \(lists.first { $0.id == id }?.name ?? "the list").")
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
