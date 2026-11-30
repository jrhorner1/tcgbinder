// A card's page: its picture, and each group of its copies (alike in finish,
// condition, price paid, date, lot and tags), with how many to keep.

import SwiftUI

struct CardView: View {
  @Environment(AppModel.self) private var model
  let key: String
  @State private var card: Card?
  @State private var error: String?
  @State private var saving = false
  /// The group being edited (its index in `card.purchases`).
  @State private var editing: EditedGroup?
  /// The card as the catalog has it, for watching it or putting it on a list.
  @State private var catalog: CatalogCard?
  @State private var watching = false
  @State private var listing = false

  struct EditedGroup: Identifiable { let index: Int; var id: Int { index } }

  var body: some View {
    List {
      if let card {
        Section {
          CardImage(url: URL(string: card.image_uri), fit: true)
            .aspectRatio(488.0 / 680.0, contentMode: .fit)
          .frame(maxWidth: 300)
          .clipShape(RoundedRectangle(cornerRadius: 12))
          .frame(maxWidth: .infinity)
          .listRowBackground(Color.clear)
        }
        Section {
          LabeledContent("Set", value: "\(card.set_name) (\(card.set.uppercased()) \(card.collector_number))")
          LabeledContent("Rarity", value: card.rarity.capitalized)
          if let type = card.type_line { LabeledContent("Type", value: type) }
          LabeledContent("Value", value: usd(card.market_value))
          LabeledContent("Price paid", value: usd(card.price_paid))
        }
        if catalog != nil {
          Section {
            Button("Watch its price…") { watching = true }
            Button("Add to a list…") { listing = true }
          }
        }
        Section {
          ForEach(Array(card.purchases.enumerated()), id: \.offset) { i, p in
            GroupRow(purchase: p, quantity: Binding(get: { p.quantity }, set: { n in change(i) { $0.quantity = n } }))
              .contentShape(Rectangle())
              .onTapGesture { editing = EditedGroup(index: i) }
          }
          .onDelete { rows in remove(rows) }
        } header: { Text("Copies") } footer: { Text("Tap a group to change it, sell from it, or split some copies off.") }
      } else if let error {
        Text(error).foregroundStyle(.red)
      } else {
        ProgressView()
      }
    }
    .sheet(item: $editing) { e in
      if let card, card.purchases.indices.contains(e.index) {
        GroupEditor(card: card, index: e.index) { purchases in save(purchases) }
      }
    }
    .sheet(isPresented: $watching) { if let catalog { WatchSheet(card: catalog) } }
    .sheet(isPresented: $listing) { if let catalog { AddToListSheet(card: catalog) { _ in } } }
    .navigationTitle(card?.name ?? "")
    .navigationBarTitleDisplayMode(.inline)
    .disabled(saving)
    .task(id: model.revision) { await load() }
  }

  private func load() async {
    do {
      card = try await model.core.get(model.gamePath("/card?key=\(q(key))"), as: OneCard.self).card
      error = nil
      struct Catalog: Decodable { let card: CatalogCard }
      if catalog == nil, let id = card?.id { catalog = try? await model.core.get(model.gamePath("/catalog?id=\(q(id))"), as: Catalog.self).card }
    } catch { self.error = error.localizedDescription }
  }

  private func change(_ i: Int, _ edit: (inout Purchase) -> Void) {
    guard var purchases = card?.purchases, purchases.indices.contains(i) else { return }
    edit(&purchases[i])
    save(purchases.filter { $0.quantity > 0 })
  }

  private func remove(_ rows: IndexSet) {
    guard var purchases = card?.purchases else { return }
    purchases.remove(atOffsets: rows)
    save(purchases)
  }

  /// Saves the card's purchases (PUT /card); none left deletes the card.
  private func save(_ purchases: [Purchase]) {
    struct Body: Encodable { let purchases: [Purchase] }
    saving = true
    Task {
      defer { saving = false }
      do {
        try await model.core.send("PUT", model.gamePath("/card?key=\(q(key))"), Body(purchases: purchases))
        model.changed()
      } catch { self.error = error.localizedDescription }
    }
  }
}

/// One group of a card's copies.
struct GroupRow: View {
  let purchase: Purchase
  @Binding var quantity: Int

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text("\(finishName(purchase.finish)) · \(purchase.condition)").font(.body.weight(.medium))
        Spacer()
        Stepper("\(quantity)", value: $quantity, in: 0...999).fixedSize()
      }
      HStack(spacing: 8) {
        if purchase.price_paid > 0 { Text("\(usd(purchase.price_paid)) each") }
        if !purchase.acquired_date.isEmpty { Text(purchase.acquired_date) }
        if let m = purchase.market, m > 0 { Text("worth \(usd(m))") }
      }
      .font(.caption).foregroundStyle(.secondary)
      let tags = purchase.tags.filter { !$0.hasPrefix("lot:") }
      if !tags.isEmpty || !purchase.lot.isEmpty {
        Text(((purchase.lot.isEmpty ? [] : ["📦 in a lot"]) + tags).joined(separator: " · ")).font(.caption).foregroundStyle(.blue)
      }
    }
  }
}
