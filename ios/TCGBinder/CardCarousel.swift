// The carousel (Cards and Browse): the cards one at a time, full size in the middle, with the ones
// either side turned away and smaller. Swipe sideways to move; it settles on a card.
// A quick flick spins past many cards. Tap the middle card to turn it over, and pinch or double-tap it to look
// closer, full screen. Swipe up for its details and copies:
// the cards either side fade away, the middle card moves up and its details fade in below. Swipe the card down to
// come back.

import SwiftUI

struct CardCarousel: View {
  let cards: [CarouselCard]
  /// Where to remember the card you were on (Browse: one per set), so coming back
  /// starts there; nil starts at the first card each time.
  var remember: String? = nil
  /// The card in the middle.
  @State private var current: String?
  /// Whether you've swiped it (not just the cards moving as more load).
  @State private var touched = false
  /// The card turned over to its back, if any.
  @State private var flipped: String?
  /// The card whose details are open below it (the carousel set aside).
  @State private var details: CarouselCard?
  /// Where the cards sit in the view, to move the middle one up to the top.
  @State private var cardsTop: CGFloat = 0
  /// The middle card open full screen to look closer, and whether it opened zoomed in
  /// (a double tap).
  @State private var viewing: CarouselCard?
  @State private var viewZoomed = false

  var body: some View {
    GeometryReader { geo in
      // As big as fits: two-thirds of the width, or the height left after the caption.
      let width = min(geo.size.width * 0.66, (geo.size.height - 130) * 488 / 680)
      let height = width * 680 / 488
      // With details open: the card at a third of the height, at the top.
      let shrink = min(1, geo.size.height * 0.36 / height)
      let open = details != nil
      ZStack(alignment: .top) {
      VStack(spacing: 16) {
        Spacer(minLength: 0)
        ScrollView(.horizontal) {
          LazyHStack(spacing: 0) {
            ForEach(cards) { card in
              FlipCard(uri: card.image_uri, angle: flipped == card.key ? 180 : 0)
                .frame(width: width, height: width * 680 / 488)
                .clipShape(RoundedRectangle(cornerRadius: width * 0.045))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { if current == card.key { look(at: card, zoomed: true) } }
                .onTapGesture {
                  if current == card.key {
                    withAnimation(.spring(duration: 0.5)) { flipped = flipped == card.key ? nil : card.key }
                  } else {
                    withAnimation { current = card.key }
                  }
                }
                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                  // Neighbours turn away, shrink and draw in towards the middle card.
                  content
                    .rotation3DEffect(.degrees(phase.value * -30), axis: (x: 0, y: 1, z: 0), anchor: phase.value > 0 ? .leading : .trailing, perspective: 0.5)
                    .scaleEffect(1 - abs(phase.value) * 0.12)
                    .offset(x: -phase.value * width * 0.1)
                    .opacity(1 - abs(phase.value) * 0.3)
                }
                .gesture(MagnifyGesture().onChanged { g in
                  if g.magnification > 1.08, viewing == nil, current == card.key { look(at: card, zoomed: false) }
                })
                // With details open, only the middle card stays.
                .opacity(open && card.key != current ? 0 : 1)
                .id(card.key)
            }
          }
          .scrollTargetLayout()
        }
        .scrollDisabled(open)
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never)) // a quick flick spins past many cards
        // Sideways only: no give up and down while swiping.
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .scrollPosition(id: $current, anchor: .center)
        .contentMargins(.horizontal, (geo.size.width - width) / 2, for: .scrollContent)
        .contentMargins(.vertical, 0, for: .scrollContent)
        .scrollClipDisabled()
        .frame(height: width * 680 / 488)
        .sensoryFeedback(.selection, trigger: current)
        .onScrollPhaseChange { _, phase in if phase == .interacting { touched = true } }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("carousel")).minY } action: { cardsTop = $0 }
        // With details open: smaller, and up at the top.
        .scaleEffect(open ? shrink : 1, anchor: .top)
        .offset(y: open ? 8 - cardsTop : 0)

        caption.opacity(open ? 0 : 1)
        Spacer(minLength: 0)
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .contentShape(Rectangle())
      // A swipe up (mostly up, not sideways) opens the middle card's details; with them
      // open, a swipe down closes them.
      .simultaneousGesture(
        DragGesture(minimumDistance: 24).onEnded { drag in
          let t = drag.translation
          guard abs(t.height) > abs(t.width) * 1.5 else { return }
          if t.height < -60, !open, let card = cards.first(where: { $0.key == current }) { show(card) }
          if t.height > 60, open { show(nil) }
        }
      )

      if let details {
        VStack(spacing: 0) {
          Button { show(nil) } label: { Image(systemName: "chevron.compact.down").font(.title2).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to the cards")
          CardView(key: details.key, showsPicture: false)
        }
        .padding(.top, 8 + height * shrink + 4)
        .transition(.opacity.combined(with: .offset(y: 40)))
      }
      }
      .coordinateSpace(name: "carousel")
    }
    .onAppear { place() }
    // Cards still loading (Browse loads a set a page at a time and sorts as it goes):
    // until you swipe, stay on the first card, or the one you were on last time.
    .onChange(of: cards.map(\.key)) { place() }
    // Presented from the carousel, not from a card: a card turned in 3D can't present
    // one (see CardView).
    .fullScreenCover(item: $viewing) { card in
      CardViewer(uri: card.image_uri, flipped: Binding(get: { flipped == card.key }, set: { flipped = $0 ? card.key : nil }), startZoomed: viewZoomed)
    }
    .transaction(value: viewing) { $0.disablesAnimations = true }
    .onChange(of: current) { _, key in
      // Moving on turns the last card face up again.
      if flipped != nil { withAnimation { flipped = nil } }
      if touched, let key, let remember { CarouselMemory.set(key, for: remember) }
    }
  }

  /// Opens the middle card full screen to look closer, the side up that's showing.
  private func look(at card: CarouselCard, zoomed: Bool) {
    viewZoomed = zoomed
    viewing = card
  }

  /// Opens a card's details below it, or (nil) closes them.
  private func show(_ card: CarouselCard?) {
    withAnimation(.spring(duration: 0.45, bounce: 0.15)) { details = card }
  }

  /// Puts the remembered card (or the first) in the middle, unless you've swiped since
  /// and that card is still there.
  private func place() {
    if touched, cards.contains(where: { $0.key == current }) { return }
    let saved = remember.flatMap(CarouselMemory.get)
    current = cards.first { $0.key == saved }?.key ?? cards.first?.key
  }

  /// The middle card's name, printing and detail (value and copies), and where it is in
  /// the list.
  @ViewBuilder private var caption: some View {
    if let i = cards.firstIndex(where: { $0.key == current }) {
      let card = cards[i]
      VStack(spacing: 4) {
        Text(card.name).font(.headline).lineLimit(1)
        Text("\(card.set_name) · \(card.set.uppercased()) \(card.collector_number)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        Text(card.detail).font(.callout.monospacedDigit())
        Text("\(i + 1) of \(cards.count)").font(.caption2).foregroundStyle(.tertiary)
        Button { show(card) } label: { Image(systemName: "chevron.compact.up").font(.title2).foregroundStyle(.secondary) }
          .buttonStyle(.plain)
          .accessibilityLabel("Details and copies")
          .padding(.top, 2)
      }
      .padding(.horizontal)
      .contentTransition(.opacity)
      .animation(.default, value: current)
    }
  }
}

/// The card each remembered carousel was on, kept between launches.
enum CarouselMemory {
  private static let key = "carouselPositions"

  static func get(_ name: String) -> String? { (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[name] }

  static func set(_ card: String, for name: String) {
    var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
    all[name] = card
    UserDefaults.standard.set(all, forKey: key)
  }
}

/// A card in the carousel: a collection card or a catalog printing.
struct CarouselCard: Identifiable, Hashable {
  /// The card's key (its catalog ID), which opens its page.
  let key: String
  let name: String
  let set: String
  let set_name: String
  let collector_number: String
  let image_uri: String
  /// The line under its printing: its value and copies.
  let detail: String
  var id: String { key }

  init(_ c: Card) {
    key = c.key; name = c.name; set = c.set; set_name = c.set_name; collector_number = c.collector_number; image_uri = c.image_uri
    detail = "\(usd(c.market_value)) · \(plural(c.copy_count, "copy", "copies"))"
  }

  init(_ c: CatalogCard, owned: Int) {
    key = c.id; name = c.name; set = c.set; set_name = c.set_name; collector_number = c.collector_number; image_uri = c.image_uri
    let price = c.market?[c.finishes.first ?? "nonfoil"] ?? c.market?.values.min()
    detail = [price.map(usd), owned > 0 ? "you own \(owned)" : "not owned"].compactMap { $0 }.joined(separator: " · ")
  }
}

/// A card that turns over (in the carousel and on the card's page): its front up to a
/// quarter turn, its back past it. The back is the card's other face, or the card back
/// for a card with one face.
struct FlipCard: View, Animatable {
  /// The card's picture (image_uri).
  let uri: String
  var angle: Double

  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }

  var body: some View {
    Group {
      if angle < 90 {
        ZStack {
          back.hidden() // loaded ahead, so it's there when the card turns
          CardImage(url: largeImage(uri), fit: true)
        }
      } else {
        back.scaleEffect(x: -1) // drawn the right way round once turned
      }
    }
    .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
  }

  private var back: CardImage { CardImage(url: backImage(uri) ?? cardBack, fit: true, fallback: cardBack) }
}
