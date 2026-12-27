// A card's page: its picture and details, and each group of its copies (alike in
// finish, condition, price paid, date, lot and tags), with how many to keep. A card you
// don't own (from a list, a search or Browse: its key is its catalog ID) shows the
// catalog's printing instead, with Add to the collection.

import SwiftUI

struct CardView: View {
  @Environment(AppModel.self) private var model
  let key: String
  /// Shown under its picture already (the carousel's details): leave the picture out.
  var showsPicture = true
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
  /// The picture shown full screen.
  @State private var viewedURI = ""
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
        if showsPicture { Section { picture(catalog.image_uri) } }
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
        if showsPicture { Section { picture(card.image_uri) } }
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
    // Here on the page, not on the picture: a full-screen view presented from the
    // picture closed itself at once while the card was turned over (its row turned
    // in 3D), and with iOS's zoom from the picture that stopped the app.
    .fullScreenCover(isPresented: $viewing) {
      CardViewer(uri: viewedURI, flipped: $flipped, startZoomed: viewZoomed)
    }
    .transaction(value: viewing) { $0.disablesAnimations = true }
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
      .onTapGesture(count: 2) { view(uri, zoomed: true) }
      .onTapGesture { withAnimation(.spring(duration: 0.5)) { flipped.toggle() } }
      .gesture(MagnifyGesture().onChanged { g in if g.magnification > 1.08, !viewing { view(uri, zoomed: false) } })
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(flipped ? "Show the front" : "Turn the card over")
      .accessibilityAction(named: "Look closer") { view(uri, zoomed: false) }
      .frame(maxWidth: .infinity)
      .listRowBackground(Color.clear)
  }

  /// Opens the picture full screen (zoomed in, for a double tap).
  private func view(_ uri: String, zoomed: Bool) {
    viewedURI = uri
    viewZoomed = zoomed
    viewing = true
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
/// down (at normal size), pinch in, or ✕ to close. The zooming is UIKit's scroll view,
/// as in Photos, so it moves smoothly and keeps going when you let go.
struct CardViewer: View {
  let uri: String
  @Binding var flipped: Bool
  var startZoomed = false
  @Environment(\.dismiss) private var dismiss
  @State private var front: UIImage?
  @State private var back: UIImage?
  /// Faded in once open; faded out before closing.
  @State private var shown = false

  var body: some View {
    ZoomingCard(image: flipped ? back ?? front : front, flipped: flipped, startZoomed: startZoomed,
                tap: { flipped.toggle() }, close: close)
      .ignoresSafeArea()
      .overlay(alignment: .topTrailing) {
        Button(action: close) {
          Image(systemName: "xmark").font(.body.weight(.semibold)).padding(12).background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("Close")
        .padding()
      }
      .opacity(shown ? 1 : 0)
      .presentationBackground(.clear)
      .statusBarHidden()
      .onAppear { withAnimation(.easeOut(duration: 0.2)) { shown = true } }
      .task {
        front = await cardPicture(largeImage(uri))
        back = await cardPicture(backImage(uri) ?? cardBack, fallback: cardBack)
      }
  }

  /// Fades out, then closes without the cover's slide.
  private func close() {
    withAnimation(.easeIn(duration: 0.18)) { shown = false } completion: {
      var t = Transaction()
      t.disablesAnimations = true
      withTransaction(t) { dismiss() }
    }
  }
}

/// UIKit's zooming scroll view around one card picture.
struct ZoomingCard: UIViewRepresentable {
  let image: UIImage?
  let flipped: Bool
  let startZoomed: Bool
  let tap: () -> Void
  let close: () -> Void

  func makeUIView(context: Context) -> ZoomView {
    let v = ZoomView()
    v.startZoomed = startZoomed
    return v
  }

  func updateUIView(_ v: ZoomView, context: Context) {
    v.onTap = tap
    v.onClose = close
    v.show(image, flipped: flipped)
  }
}

/// The scroll view: the card fitted to the screen, zoomed by pinching or double-tapping,
/// centred while it's smaller than the screen. At normal size a pull down closes it.
final class ZoomView: UIScrollView, UIScrollViewDelegate {
  private let imageView = UIImageView()
  var onTap: (() -> Void)?
  var onClose: (() -> Void)?
  var startZoomed = false
  private var shownFlipped: Bool?
  private var fitted = CGSize.zero
  /// The smallest zoom during a pinch (below 1 while pinching in), to close on a pinch in.
  private var lowest: CGFloat = 1
  private var closing = false

  override init(frame: CGRect) {
    super.init(frame: frame)
    delegate = self
    backgroundColor = .black
    minimumZoomScale = 1
    maximumZoomScale = 4 // past this Scryfall's large picture (672 pixels wide) only blurs
    showsVerticalScrollIndicator = false
    showsHorizontalScrollIndicator = false
    alwaysBounceVertical = true
    contentInsetAdjustmentBehavior = .never
    decelerationRate = .normal
    imageView.contentMode = .scaleAspectFit
    imageView.layer.cornerRadius = 16
    imageView.layer.cornerCurve = .continuous
    imageView.clipsToBounds = true
    addSubview(imageView)

    let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
    double.numberOfTapsRequired = 2
    addGestureRecognizer(double)
    let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
    single.require(toFail: double)
    addGestureRecognizer(single)
  }

  required init?(coder: NSCoder) { fatalError("not used") }

  /// Shows the face up, turning the card over when it changes.
  func show(_ image: UIImage?, flipped: Bool) {
    if let was = shownFlipped, was != flipped, image != nil {
      UIView.transition(with: imageView, duration: 0.45, options: flipped ? .transitionFlipFromRight : .transitionFlipFromLeft) {
        self.imageView.image = image
      }
    } else if imageView.image !== image {
      imageView.image = image
    }
    shownFlipped = flipped
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // The card as big as fits, with a margin; only at normal size (zooming scales it).
    let avail = bounds.insetBy(dx: 12, dy: 12).size
    guard avail.width > 0, avail.height > 0 else { return }
    let s = min(avail.width / 488, avail.height / 680)
    let size = CGSize(width: 488 * s, height: 680 * s)
    if zoomScale == 1, size != fitted {
      fitted = size
      imageView.frame = CGRect(origin: .zero, size: size)
      contentSize = size
      centre()
      contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
      if startZoomed {
        startZoomed = false
        DispatchQueue.main.async { self.zoom(at: CGPoint(x: size.width / 2, y: size.height / 2), to: 2.5) }
      }
    }
  }

  /// Keeps the card centred while it's smaller than the screen.
  private func centre() {
    let x = max((bounds.width - contentSize.width) / 2, 0)
    let y = max((bounds.height - contentSize.height) / 2, 0)
    contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
  }

  private func zoom(at point: CGPoint, to scale: CGFloat) {
    let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
    zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
  }

  @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
    if zoomScale > 1.01 { setZoomScale(1, animated: true) } else { zoom(at: g.location(in: imageView), to: 2.5) }
  }

  @objc private func tapped() { onTap?() }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

  func scrollViewDidZoom(_ scrollView: UIScrollView) {
    lowest = min(lowest, zoomScale)
    centre()
  }

  func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
    if lowest < 0.8 { finish() }
    lowest = 1
  }

  /// At normal size, pulling the card down fades the black behind it.
  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard zoomScale <= 1.01 else { backgroundColor = .black; return }
    let pull = max(-(contentOffset.y + contentInset.top), 0)
    backgroundColor = UIColor.black.withAlphaComponent(1 - min(pull / 600, 0.6))
  }

  func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
    guard zoomScale <= 1.01 else { return }
    let pull = -(contentOffset.y + contentInset.top)
    if pull > 120 || (pull > 40 && velocity.y < -1.2) { finish() }
  }

  private func finish() {
    guard !closing else { return }
    closing = true
    onClose?()
  }
}
