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
  /// The picture open full screen, to zoom in; and whether it opened zoomed (a double tap).
  @State private var viewing = false
  @State private var viewZoomed = false
  @Namespace private var picturePlace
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

  /// The card's picture: tap it to turn the card over; pinch or double-tap it to open
  /// it full screen and look closer.
  private func picture(_ uri: String) -> some View {
    FlipCard(uri: uri, angle: flipped ? 180 : 0)
      .aspectRatio(488.0 / 680.0, contentMode: .fit)
      .frame(maxWidth: 300)
      .clipShape(RoundedRectangle(cornerRadius: 12))
      .contentShape(Rectangle())
      .matchedTransitionSource(id: "picture", in: picturePlace)
      .onTapGesture(count: 2) { viewZoomed = true; viewing = true }
      .onTapGesture { withAnimation(.spring(duration: 0.5)) { flipped.toggle() } }
      .gesture(MagnifyGesture().onChanged { g in if g.magnification > 1.08, !viewing { viewZoomed = false; viewing = true } })
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(flipped ? "Show the front" : "Turn the card over")
      .accessibilityAction(named: "Look closer") { viewing = true }
      .frame(maxWidth: .infinity)
      .listRowBackground(Color.clear)
      .fullScreenCover(isPresented: $viewing) {
        CardViewer(uri: uri, flipped: $flipped, startZoomed: viewZoomed)
          .navigationTransition(.zoom(sourceID: "picture", in: picturePlace))
      }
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

/// A card's picture full screen, to look closer: pinch to zoom (up to 4×), drag to move
/// around while zoomed, double-tap to zoom in or back out, tap to turn it over. Swipe
/// down (at normal size), pinch in, or ✕ to close.
struct CardViewer: View {
  let uri: String
  @Binding var flipped: Bool
  var startZoomed = false
  @Environment(\.dismiss) private var dismiss
  @State private var scale: CGFloat = 1
  @GestureState private var pinch: CGFloat = 1
  @State private var pan: CGSize = .zero
  @GestureState private var drag: CGSize = .zero
  /// How far a swipe down at normal size has pulled the card (it springs back short of
  /// closing).
  @State private var pull: CGFloat = 0
  /// The card's size on screen before zooming, and the screen's.
  @State private var card: CGSize = .zero
  @State private var screen: CGSize = .zero

  /// Past this the picture (Scryfall's large, 672 pixels wide) only blurs.
  private let maxScale: CGFloat = 4

  var body: some View {
    let s = min(max(scale * pinch, 1), maxScale)
    FlipCard(uri: uri, angle: flipped ? 180 : 0)
      .aspectRatio(488.0 / 680.0, contentMode: .fit)
      .clipShape(RoundedRectangle(cornerRadius: 16))
      .onGeometryChange(for: CGSize.self) { $0.size } action: { card = $0 }
      .padding(12)
      .scaleEffect(s)
      .offset(s > 1 ? clamped(CGSize(width: pan.width + drag.width, height: pan.height + drag.height), at: s) : CGSize(width: 0, height: pull))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onGeometryChange(for: CGSize.self) { $0.size } action: { screen = $0 }
      .background(.black.opacity(s > 1 ? 1 : 1 - min(pull / 600, 0.6)))
      .contentShape(Rectangle())
      .onTapGesture(count: 2) {
        withAnimation(.spring(duration: 0.35)) {
          if scale > 1 { scale = 1; pan = .zero } else { scale = 2.5 }
        }
      }
      .onTapGesture { withAnimation(.spring(duration: 0.5)) { flipped.toggle() } }
      .gesture(
        MagnifyGesture()
          .updating($pinch) { g, state, _ in state = g.magnification }
          .onEnded { g in
            // Pinching in from the card's own size closes it.
            if scale <= 1, g.magnification < 0.8 { dismiss(); return }
            scale = min(max(scale * g.magnification, 1), maxScale)
            pan = scale > 1 ? clamped(pan, at: scale) : .zero
          }
      )
      // Zoomed, a drag moves around; at normal size, the card follows a swipe down and
      // closes past a short way.
      .gesture(
        DragGesture(minimumDistance: 4)
          .updating($drag) { g, state, _ in if scale > 1 { state = g.translation } }
          .onChanged { g in if scale <= 1 { pull = max(g.translation.height, 0) } }
          .onEnded { g in
            if scale > 1 {
              pan = clamped(CGSize(width: pan.width + g.translation.width, height: pan.height + g.translation.height), at: scale)
            } else if g.translation.height > 120 || g.predictedEndTranslation.height > 300 {
              dismiss()
            } else {
              withAnimation(.spring(duration: 0.3)) { pull = 0 }
            }
          }
      )
      .presentationBackground(.clear)
      .overlay(alignment: .topTrailing) {
        Button { dismiss() } label: {
          Image(systemName: "xmark").font(.body.weight(.semibold)).padding(12).background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("Close")
        .padding()
      }
      .statusBarHidden()
      .onAppear { if startZoomed { scale = 2.5 } }
  }

  /// Keeps the zoomed card from moving further than its edges reaching the screen's.
  private func clamped(_ o: CGSize, at s: CGFloat) -> CGSize {
    let maxX = max(0, ((card.width + 24) * s - screen.width) / 2)
    let maxY = max(0, ((card.height + 24) * s - screen.height) / 2)
    return CGSize(width: min(max(o.width, -maxX), maxX), height: min(max(o.height, -maxY), maxY))
  }
}
