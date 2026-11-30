// Add: search the catalog and add copies of a printing.

import SwiftUI

struct AddView: View {
  @Environment(AppModel.self) private var model
  @State private var text = ""
  @State private var results: SearchResults?
  @State private var error: String?
  @State private var adding: CatalogCard?
  @State private var added: String?

  var body: some View {
    NavigationStack {
      List {
        if let added { Text(added).foregroundStyle(.green) }
        if let results {
          ForEach(Array(results.cards.enumerated()), id: \.element.id) { i, c in
            Button { adding = c } label: {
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
          }
        } else if let error {
          Text(error).foregroundStyle(.red)
        } else {
          Text("Search for a card by name, or a name and set code (Shock M19).").foregroundStyle(.secondary)
        }
      }
      .listStyle(.plain)
      .navigationTitle("Add a card")
      .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Card name")
      .onSubmit(of: .search) { Task { await search() } }
      .sheet(item: $adding) { c in AddSheet(card: c) { message in added = message; Task { await search() } } }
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
          TextField("Price paid each", text: $paid).keyboardType(.decimalPad)
        } footer: {
          if let m = card.market?[finish], m > 0 { Text("Worth \(usd(m)) each") }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(card.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Add") { Task { await add() } } }
      }
      .onAppear { finish = card.finishes.first ?? "nonfoil" }
    }
    .presentationDetents([.medium, .large])
  }

  private func add() async {
    struct Body: Encodable {
      let card: CatalogCard; let quantity: Int; let finish: String; let condition: String
      let price_paid: Double; let acquired_date: String; let lot: String; let tags: [String]
    }
    let today = localDate(Date())
    let body = Body(card: card, quantity: quantity, finish: finish, condition: condition,
                    price_paid: Double(paid.replacingOccurrences(of: ",", with: ".")) ?? 0, acquired_date: today, lot: "", tags: [])
    do {
      try await model.core.send("POST", model.gamePath("/cards"), body)
      model.changed()
      done("Added \(plural(quantity, "copy", "copies")) of \(card.name).")
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
