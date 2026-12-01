// Search: look up any card, owned or not, and Browse the catalog's sets. A card opens
// its page (CardView), which offers adding it, watching it and putting it on a list.

import SwiftUI

struct SearchView: View {
  @Environment(AppModel.self) private var model
  @State private var text = ""
  @State private var results: SearchResults?
  /// The text `results` were found for.
  @State private var searched = ""
  @State private var sets: [CatalogSet] = []
  @State private var searching = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      List {
        let typed = text.trimmingCharacters(in: .whitespaces)
        if let results, !typed.isEmpty, typed == searched {
          let found = matchingSets(typed)
          if !found.isEmpty {
            Section("Sets") { ForEach(found.prefix(5)) { s in NavigationLink { BrowseSetView(set: s) } label: { SetLine(set: s) } } }
          }
          Section(results.cards.isEmpty ? "No cards found" : "Cards") {
            ForEach(Array(results.cards.enumerated()), id: \.element.id) { i, c in
              NavigationLink { CardView(key: c.id) } label: { CatalogRow(card: c, owned: results.owned.indices.contains(i) ? results.owned[i] : 0) }
            }
            if let next = results.next, !next.isEmpty {
              Button(searching ? "Loading…" : "More results") { Task { await search(next: next) } }.disabled(searching)
            }
          }
        } else if !typed.isEmpty {
          Section { Button("Search cards for “\(typed)”", systemImage: "magnifyingglass") { Task { await search() } } }
          let found = matchingSets(typed)
          if !found.isEmpty { Section("Sets") { ForEach(found) { s in NavigationLink { BrowseSetView(set: s) } label: { SetLine(set: s) } } } }
        } else {
          Section {
            ForEach(sets) { s in NavigationLink { BrowseSetView(set: s) } label: { SetLine(set: s) } }
          } header: { Text("Browse sets") } footer: { if sets.isEmpty && error == nil { ProgressView() } }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle("Search")
      .searchable(text: $text, prompt: "Card name, or a set")
      .onSubmit(of: .search) { Task { await search() } }
      .overlay { if searching && results == nil { ProgressView() } }
      .task { await loadSets() }
    }
  }

  /// Sets whose name has the text, after the one with it as its code.
  private func matchingSets(_ text: String) -> [CatalogSet] {
    let exact = sets.filter { $0.code.caseInsensitiveCompare(text) == .orderedSame }
    return exact + sets.filter { $0.code.caseInsensitiveCompare(text) != .orderedSame && $0.name.localizedCaseInsensitiveContains(text) }
  }

  private func loadSets() async {
    guard sets.isEmpty else { return }
    struct Reply: Decodable { let sets: [CatalogSet] }
    do { sets = try await model.core.get(model.gamePath("/catalog/sets"), as: Reply.self).sets; error = nil } catch { self.error = error.localizedDescription }
  }

  private func search(next: String = "") async {
    let typed = text.trimmingCharacters(in: .whitespaces)
    guard !typed.isEmpty else { return }
    searching = true
    defer { searching = false }
    do {
      let page: SearchResults = try await model.core.get(model.gamePath("/search?text=\(q(typed))&next=\(q(next))"))
      if next.isEmpty || results == nil {
        results = page
      } else {
        results?.cards += page.cards
        results?.owned += page.owned
        results?.next = page.next
      }
      searched = typed
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}

/// A set in Browse's list.
struct SetLine: View {
  let set: CatalogSet

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(set.name).lineLimit(1)
      Text([set.code.uppercased(), String(set.released.prefix(4)), set.cards.map { plural($0, "card", "cards") }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}

/// A catalog printing in a list of results.
struct CatalogRow: View {
  let card: CatalogCard
  let owned: Int

  var body: some View {
    HStack(spacing: 12) {
      Thumb(uri: card.image_uri)
      VStack(alignment: .leading, spacing: 2) {
        Text(card.name).foregroundStyle(.primary).lineLimit(1)
        Text("\(card.set.uppercased()) \(card.collector_number) · \(card.set_name)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        if owned > 0 { Text("own \(owned)").font(.caption.weight(.medium)).foregroundStyle(.green) }
        if let m = card.market?.values.min(), m > 0 { Text(usd(m)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
      }
    }
  }
}

/// One set's cards, in collector-number order: a list, a grid of pictures or the
/// carousel.
struct BrowseSetView: View {
  @Environment(AppModel.self) private var model
  let set: CatalogSet
  @State private var cards: [CatalogCard] = []
  @State private var owned: [String: Int] = [:]
  @State private var loading = true
  @State private var show = Show.all
  @State private var error: String?
  /// How the set's cards are shown; kept between launches, apart from Cards' choice.
  @AppStorage("browseLayout") private var layout = CardsLayout.grid

  enum Show: String, CaseIterable { case all = "All", owned = "Owned", missing = "Missing" }

  var body: some View {
    let shown = cards.filter { c in
      switch show {
      case .all: true
      case .owned: (owned[c.id] ?? 0) > 0
      case .missing: (owned[c.id] ?? 0) == 0
      }
    }
    VStack(alignment: .leading, spacing: 8) {
      VStack(alignment: .leading, spacing: 8) {
        Picker("Show", selection: $show) { ForEach(Show.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
          .pickerStyle(.segmented)
        let have = cards.filter { (owned[$0.id] ?? 0) > 0 }.count
        HStack {
          Text(loading ? "Loading… \(cards.count) cards so far" : "You own \(have) of \(plural(cards.count, "card", "cards")).")
            .font(.footnote).foregroundStyle(.secondary)
          Spacer()
          if have > 0 { NavigationLink("Completion") { SetView(code: set.code, name: set.name) }.font(.footnote) }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .padding(.horizontal)
      switch layout {
      case .list:
        List(shown) { c in
          NavigationLink { CardView(key: c.id) } label: { CatalogRow(card: c, owned: owned[c.id] ?? 0) }
        }
        .listStyle(.plain)
      case .grid:
        ScrollView {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 14) {
            ForEach(shown) { c in
              NavigationLink { CardView(key: c.id) } label: { Tile(card: c, owned: owned[c.id] ?? 0) }
                .buttonStyle(.plain)
            }
          }
          .padding(.horizontal)
        }
      case .carousel:
        if shown.isEmpty {
          if !loading { ContentUnavailableView("No cards", systemImage: "rectangle.stack") }
        } else {
          CardCarousel(cards: shown.map { CarouselCard($0, owned: owned[$0.id] ?? 0) }, remember: "browse:\(set.code)")
        }
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .toolbar {
      Menu {
        Picker("Show as", selection: $layout) {
          ForEach(CardsLayout.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0) }
        }
        .pickerStyle(.inline)
      } label: { Label("Show as", systemImage: layout.icon) }
    }
    .navigationTitle(set.name)
    .navigationBarTitleDisplayMode(.inline)
    .task(id: model.revision) { await load() }
  }

  /// Every page of the set (Scryfall gives 175 cards a page), shown as they come.
  private func load() async {
    var next = ""
    var all: [CatalogCard] = []
    var have: [String: Int] = [:]
    loading = true
    defer { loading = false }
    do {
      repeat {
        let page: SearchResults = try await model.core.get(model.gamePath("/search?set=\(q(set.code))&next=\(q(next))"))
        for (i, c) in page.cards.enumerated() { have[c.id] = page.owned.indices.contains(i) ? page.owned[i] : 0 }
        all += page.cards
        cards = all.sorted { numberOrder($0.collector_number, $1.collector_number) }
        owned = have
        next = page.next ?? ""
      } while !next.isEmpty && !Task.isCancelled
      error = nil
    } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
  }

  /// Collector numbers in the order printed: 2 before 10, 10 before 10a.
  private func numberOrder(_ a: String, _ b: String) -> Bool {
    let na = Int(a.prefix { $0.isNumber }), nb = Int(b.prefix { $0.isNumber })
    switch (na, nb) {
    case let (x?, y?) where x != y: return x < y
    case (nil, _?): return false
    case (_?, nil): return true
    default: return a.localizedStandardCompare(b) == .orderedAscending
    }
  }

  /// A card in the grid: its picture, dimmed when you have none, and how many you own.
  struct Tile: View {
    let card: CatalogCard
    let owned: Int

    var body: some View {
      VStack(spacing: 4) {
        CardImage(url: URL(string: card.image_uri))
          .aspectRatio(488.0 / 680.0, contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 6))
          .opacity(owned > 0 ? 1 : 0.55)
          .overlay(alignment: .topTrailing) {
            if owned > 0 {
              Text("×\(owned)").font(.caption2.weight(.bold)).padding(.horizontal, 5).padding(.vertical, 2)
                .background(.green, in: Capsule()).foregroundStyle(.white).padding(4)
            }
          }
        Text("#\(card.collector_number)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
      }
    }
  }
}
