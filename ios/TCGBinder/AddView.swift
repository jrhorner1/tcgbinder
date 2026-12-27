// Add: search the catalog and add copies of a printing. Opened by the + on Home and
// Cards, and from a lot's or a list's page.

import SwiftUI

struct AddView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  /// Opened from a lot's page: cards go into it.
  var lot: Lot? = nil
  /// Opened from a list's page: cards go on it instead of into the collection.
  var listID: String? = nil
  @State private var listing: CatalogCard?
  @State private var watching: CatalogCard?
  @State private var into = ""
  @State private var lots: [Lot] = []
  @State private var text = ""
  @State private var results: SearchResults?
  @State private var error: String?
  @State private var adding: CatalogCard?
  @State private var added: String?
  @State private var scanning = false

  var body: some View {
    NavigationStack {
      List {
        if lot == nil && listID == nil && !lots.filter(\.open).isEmpty {
          Picker("Bought", selection: $into) {
            Text("On its own").tag("")
            ForEach(lots.filter(\.open)) { l in Text("📦 \(l.name)").tag(l.id) }
          }
        }
        if let added { Text(added).foregroundStyle(.green) }
        if let results {
          ForEach(Array(results.cards.enumerated()), id: \.element.id) { i, c in
            Button { if listID != nil { listing = c } else { adding = c } } label: {
              HStack(spacing: 12) {
                Thumb(uri: c.image_uri)
                VStack(alignment: .leading, spacing: 2) {
                  Text(c.name).foregroundStyle(.primary).lineLimit(1)
                  Text("\(c.set.uppercased()) \(c.collector_number) · \(c.set_name)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                let owned = results.owned.indices.contains(i) ? results.owned[i] : 0
                if owned > 0 { Text("own \(owned)").font(.caption).foregroundStyle(.secondary) }
              }
            }
            .contextMenu {
              Button("Add to a list…") { listing = c }
              Button("Watch its price…") { watching = c }
            }
          }
        } else if let error {
          Text(error).foregroundStyle(.red)
        } else {
          Text(model.words.searchExample.isEmpty ? "Search for a card by name." : "Search for a card by name (e.g. \(model.words.searchExample)).").foregroundStyle(.secondary)
        }
      }
      .listStyle(.plain)
      .navigationTitle(lot.map { "Add to \($0.name)" } ?? (listID != nil ? "Add to the list" : "Add a card"))
      .navigationBarTitleDisplayMode(.inline)
      .sheet(item: $listing) { c in AddToListSheet(card: c, listID: listID) { message in added = message } }
      .sheet(item: $watching) { c in WatchSheet(card: c) }
      .toolbar {
        if model.canScan {
          ToolbarItem(placement: .primaryAction) { Button { scanning = true } label: { Label("Scan", systemImage: "camera.viewfinder") } }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .fullScreenCover(isPresented: $scanning) { ScanView(lot: lots.first { $0.id == into } ?? lot) }
      .task(id: model.revision) {
        if let lot { into = lot.id } else { lots = (try? await model.core.get(model.gamePath("/lots"), as: [Lot].self)) ?? [] }
      }
      .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Card name")
      .onSubmit(of: .search) { Task { await search() } }
      .sheet(item: $adding) { c in AddSheet(card: c, lot: lots.first { $0.id == into } ?? lot) { message in added = message; Task { await search() } } }
    }
  }

  private func search() async {
    guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
    do {
      results = try await model.core.get(model.gamePath("/search?text=\(q(text))"))
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}

/// How many copies of a printing to add, in which finish and condition, at what price.
struct AddSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let card: CatalogCard
  /// The open lot the copies go into (its price and date replace those here).
  let lot: Lot?
  let done: (String) -> Void
  @State private var quantity = 1
  @State private var finish = ""
  @State private var condition = "NM"
  @State private var paid = ""
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Stepper("Copies: \(quantity)", value: $quantity, in: 1...999)
          Picker("Finish", selection: $finish) {
            ForEach(card.finishes.isEmpty ? ["nonfoil"] : card.finishes, id: \.self) { Text(finishName($0)).tag($0) }
          }
          Picker("Condition", selection: $condition) {
            ForEach(["NM", "LP", "MP", "HP", "DMG"], id: \.self) { Text($0).tag($0) }
          }
          if lot == nil { TextField("Price paid each", text: $paid).keyboardType(.decimalPad) }
        } footer: {
          VStack(alignment: .leading) {
            if let m = card.market?[finish], m > 0 { Text("Worth \(usd(m)) each") }
            if let lot { Text("Into 📦 \(lot.name): it shares the lot's price and date.") }
          }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(card.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Add") { Task { await add() } } }
      }
      .onAppear {
        finish = card.finishes.first ?? "nonfoil"
        condition = model.settings.default_condition
      }
    }
    .presentationDetents([.medium, .large])
  }

  private func add() async {
    struct Body: Encodable {
      let card: CatalogCard; let quantity: Int; let finish: String; let condition: String
      let price_paid: Double; let acquired_date: String; let lot: String; let tags: [String]
    }
    // Settings → Acquired date: today, or left empty.
    let today = model.settings.default_date == "none" ? "" : localDate(Date())
    let body = Body(card: card, quantity: quantity, finish: finish, condition: condition,
                    price_paid: Double(paid.replacingOccurrences(of: ",", with: ".")) ?? 0, acquired_date: today, lot: lot?.id ?? "", tags: [])
    do {
      try await model.core.send("POST", model.gamePath("/cards"), body)
      model.changed()
      done("Added \(plural(quantity, "copy", "copies")) of \(card.name).")
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

extension View {
  /// The + that opens Add, for a tab's first page.
  func addButton() -> some View { modifier(AddButton()) }
}

private struct AddButton: ViewModifier {
  @State private var adding = false

  func body(content: Content) -> some View {
    content
      .toolbar { ToolbarItem(placement: .topBarLeading) { Button { adding = true } label: { Label("Add cards", systemImage: "plus") } } }
      .sheet(isPresented: $adding) { AddView() }
  }
}
