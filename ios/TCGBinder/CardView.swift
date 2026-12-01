// A card's page: its picture and details, and each group of its copies (alike in
// finish, condition, price paid, date, lot and tags), with how many to keep. A card you
// don't own (from a list, a search or Browse: its key is its catalog ID) shows the
// catalog's printing instead, with Add to the collection.

import SwiftUI

struct CardView: View {
  @Environment(AppModel.self) private var model
  let key: String
  @State private var card: Card?
  /// Not in the collection: the page shows `catalog` alone.
  @State private var notOwned = false
  @State private var details: [Detail] = []
  /// Other printings of the card you own.
  @State private var others: [Card] = []
  @State private var adding = false
  /// Turned over to its back (tap the picture).
  @State private var flipped = false
  /// How far the picture is pinched in, and the point it grows from.
  @State private var zoom: CGFloat = 1
  @State private var zoomAnchor: UnitPoint = .center
  @State private var error: String?
  @State private var saving = false
  /// The group being edited (its index in `card.purchases`).
  @State private var editing: EditedGroup?
  /// The card as the catalog has it, for watching it or putting it on a list.
  @State private var catalog: CatalogCard?
  @State private var watching = false
  @State private var listing = false

  struct EditedGroup: Identifiable { let index: Int; var id: Int { index } }
  struct Detail: Decodable, Hashable { let Label: String; let Value: String }
  struct Info: Decodable { let details: [Detail]?; let others: [Card]? }
  struct Catalog: Decodable { let card: CatalogCard; let details: [Detail]?; let others: [Card]? }

  var body: some View {
    List {
      if notOwned, let catalog {
        Section { picture(catalog.image_uri) }
        Section {
          LabeledContent("Set", value: "\(catalog.set_name) (\(catalog.set.uppercased()) \(catalog.collector_number))")
          if case .string(let r)? = catalog.raw["rarity"] { LabeledContent("Rarity", value: r.capitalized) }
          if case .string(let t)? = catalog.raw["type_line"] { LabeledContent("Type", value: t) }
          ForEach(catalog.finishes.filter { catalog.market?[$0] != nil }, id: \.self) { f in LabeledContent(finishName(f), value: usd(catalog.market?[f] ?? 0)) }
        }
        detailRows
        Section {
          Button("Add to the collection…", systemImage: "plus.circle") { adding = true }
          Button("Watch its price…", systemImage: "bell") { watching = true }
          Button("Add to a list…", systemImage: "list.bullet") { listing = true }
        } footer: { Text("You don't own this printing.") }
        otherPrintings
      } else if let card {
        Section { picture(card.image_uri) }
        Section {
          LabeledContent("Set", value: "\(card.set_name) (\(card.set.uppercased()) \(card.collector_number))")
          LabeledContent("Rarity", value: card.rarity.capitalized)
          if let type = card.type_line { LabeledContent("Type", value: type) }
          LabeledContent("Value", value: usd(card.market_value))
          LabeledContent("Price paid", value: usd(card.price_paid))
        }
        detailRows
        if catalog != nil {
          Section {
            Button("Add copies…", systemImage: "plus.circle") { adding = true }
            Button("Watch its price…", systemImage: "bell") { watching = true }
            Button("Add to a list…", systemImage: "list.bullet") { listing = true }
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
        otherPrintings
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
    .sheet(isPresented: $adding) { if let catalog { AddSheet(card: catalog, lot: nil) { _ in } } }
    .navigationTitle(card?.name ?? catalog?.name ?? "")
    .navigationBarTitleDisplayMode(.inline)
    .disabled(saving)
    .task(id: model.revision) { await load() }
  }

  private func load() async {
    do {
      let path = model.gamePath("/card?key=\(q(key))")
      let data = try await model.core.request("GET", path)
      card = try JSONDecoder().decode(OneCard.self, from: data).card
      let info = try? JSONDecoder().decode(Info.self, from: data)
      details = info?.details ?? []
      others = info?.others ?? []
      notOwned = false
      error = nil
      if catalog == nil, let id = card?.id { catalog = try? await model.core.get(model.gamePath("/catalog?id=\(q(id))"), as: Catalog.self).card }
    } catch let e as APIError where e.status == 404 {
      // Not in the collection (or its last copies were just removed): the catalog's card.
      card = nil
      do {
        let c = try await model.core.get(model.gamePath("/catalog?id=\(q(key))"), as: Catalog.self)
        catalog = c.card
        details = c.details ?? []
        others = c.others ?? []
        notOwned = true
        error = nil
      } catch { self.error = error.localizedDescription }
    } catch { self.error = error.localizedDescription }
  }

  /// The card's picture: tap it to turn the card over, pinch to look closer (it
  /// springs back when you let go).
  private func picture(_ uri: String) -> some View {
    FlipCard(uri: uri, angle: flipped ? 180 : 0)
      .aspectRatio(488.0 / 680.0, contentMode: .fit)
      .frame(maxWidth: 300)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .scaleEffect(zoom, anchor: zoomAnchor)
      .shadow(color: .black.opacity(zoom > 1 ? 0.4 : 0), radius: 16)
      .zIndex(zoom > 1 ? 1 : 0)
      .contentShape(Rectangle())
      .onTapGesture { withAnimation(.spring(duration: 0.5)) { flipped.toggle() } }
      .gesture(
        MagnifyGesture()
          .onChanged { g in
            zoomAnchor = g.startAnchor
            zoom = min(max(g.magnification, 1), 4)
          }
          .onEnded { _ in withAnimation(.spring(duration: 0.35)) { zoom = 1 } }
      )
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(flipped ? "Show the front" : "Turn the card over")
      .frame(maxWidth: .infinity)
      .listRowBackground(Color.clear)
  }

  /// The game's details about the card (mana cost, artist and so on).
  @ViewBuilder private var detailRows: some View {
    let shown = details.filter { !$0.Value.isEmpty }
    if !shown.isEmpty {
      Section { ForEach(shown, id: \.self) { d in LabeledContent(d.Label) { Text(d.Value).multilineTextAlignment(.trailing) } } }
    }
  }

  @ViewBuilder private var otherPrintings: some View {
    if !others.isEmpty {
      Section("Other printings you own") {
        ForEach(others) { o in NavigationLink { CardView(key: o.key) } label: { CardRow(card: o) } }
      }
    }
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
