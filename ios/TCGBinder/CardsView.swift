// Cards: the collection as a list, searched, filtered and sorted, each card opening its
// page. Select picks several cards for one change (a tag, a lot, deleting them).

import SwiftUI

struct CardsView: View {
  var body: some View {
    NavigationStack { CardsList().addButton() }
  }
}

/// What the collection is filtered by (GET /cards's parameters).
struct CardFilter: Equatable {
  var set = "", rarity = "", finish = "", condition = "", lot = ""
  var tags: [String] = []
  var anyTag = false
  var priceMin = "", priceMax = ""
  var unpriced = false, noPricePaid = false, untagged = false
  /// Other filters by their GET /cards parameter (Statistics' rows: language, colour…).
  var extra: [String: String] = [:]

  var active: Int {
    [set, rarity, finish, condition, lot, priceMin, priceMax].filter { !$0.isEmpty }.count + (tags.isEmpty ? 0 : 1)
      + [unpriced, noPricePaid, untagged].filter { $0 }.count + extra.count
  }

  var query: String {
    var p: [String] = []
    for (k, v) in [("set", set), ("rarity", rarity), ("finish", finish), ("condition", condition), ("lot", lot), ("price_min", priceMin), ("price_max", priceMax)] where !v.isEmpty {
      p.append("\(k)=\(q(v))")
    }
    if !tags.isEmpty { p.append("tags=\(q(tags.joined(separator: ",")))&tags_mode=\(anyTag ? "any" : "all")") }
    if unpriced { p.append("unpriced=1") }
    if noPricePaid { p.append("no_price_paid=1") }
    if untagged { p.append("untagged=1") }
    for (k, v) in extra.sorted(by: { $0.key < $1.key }) { p.append("\(q(k))=\(q(v))") }
    return p.joined(separator: "&")
  }
}

struct CardsList: View {
  @Environment(AppModel.self) private var model
  var title = "Cards"
  @State var filter = CardFilter()
  @State private var list: CardList?
  @State private var text = ""
  @State private var sort = "name"
  @State private var descending = false
  @State private var error: String?
  @State private var filtering = false
  @State private var selecting = false
  @State private var selected = Set<String>()
  @State private var bulk: BulkAction?
  @State private var exported: URL?
  /// How the cards are shown; kept between launches.
  @AppStorage("cardsLayout") private var layout = CardsLayout.list

  private let orders = [("name", "Name"), ("set", "Set (release)"), ("number", "Collector number"), ("price", "Price each"), ("value", "Value"),
                        ("gain", "Gain"), ("paid", "Price paid"), ("quantity", "How many"), ("acquired", "Acquired"), ("released", "Released"),
                        ("rarity", "Rarity"), ("tag", "Tag")]

  var body: some View {
    shown
    .navigationTitle(selecting ? "\(selected.count) selected" : title)
    // The carousel keeps still: a large title would shrink and grow as you drag.
    .navigationBarTitleDisplayMode(layout == .carousel && !selecting ? .inline : .automatic)
    .navigationDestination(for: String.self) { key in CardView(key: key) }
    // Always shown: the carousel doesn't scroll up and down to bring it back.
    .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, set, number or tag")
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        if !selecting {
          Button { filtering = true } label: { Label("Filter", systemImage: filter.active > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
          Menu {
            Picker("Show as", selection: $layout) {
              ForEach(CardsLayout.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Order", selection: $sort) { ForEach(orders, id: \.0) { Text($0.1).tag($0.0) } }
            Toggle("Highest or newest first", isOn: $descending)
            Section {
              Button("Export these as CSV") { Task { await exportShown() } }
              Button("Valuation report of these") { Task { await exportShown("report") } }
            }
          } label: { Label("View and order", systemImage: layout.icon) }
        }
        Button(selecting ? "Done" : "Select") { selecting.toggle(); selected.removeAll() }
      }
      if selecting {
        ToolbarItemGroup(placement: .bottomBar) {
          Menu("Change") {
            Button("Add a tag…") { bulk = .addTag }
            Button("Remove a tag…") { bulk = .removeTag }
            Button("Put in a lot…") { bulk = .lot }
            Button("Delete…", role: .destructive) { bulk = .delete }
          }
          .disabled(selected.isEmpty)
          Spacer()
          Button(list.map { selected.count == $0.cards.count } ?? false ? "Select none" : "Select all") {
            if let list { selected = selected.count == list.cards.count ? [] : Set(list.cards.map(\.key)) }
          }
        }
      }
    }
    // The selection's actions take the tab bar's place, as in Photos.
    .toolbar(selecting ? .hidden : .visible, for: .tabBar)
    .sheet(isPresented: $filtering) { FilterSheet(filter: $filter) }
    .sheet(item: $exported) { url in ShareSheet(url: url) }
    .sheet(item: $bulk) { action in BulkSheet(action: action, keys: Array(selected)) { selecting = false; selected.removeAll() } }
    .task(id: "\(model.revision)|\(text)|\(sort)|\(descending)|\(filter.query)") {
      try? await Task.sleep(for: .milliseconds(text.isEmpty ? 0 : 250)) // typing
      await load()
    }
  }

  /// The cards in the chosen layout. Selecting always shows the list.
  @ViewBuilder private var shown: some View {
    switch selecting ? .list : layout {
    case .list: listView
    case .grid: gridView
    case .carousel: carouselView
    }
  }

  private var listView: some View {
    List(selection: selecting ? $selected : nil) {
      if let list {
        Section {
          ForEach(list.cards) { card in
            if selecting { CardRow(card: card).tag(card.key) } else { NavigationLink(value: card.key) { CardRow(card: card) } }
          }
        } header: {
          filterBar
        } footer: {
          totals(list)
        }
      } else if let error {
        Text(error).foregroundStyle(.red)
      }
    }
    .listStyle(.plain)
    .environment(\.editMode, .constant(selecting ? .active : .inactive))
    .refreshable { await load() }
  }

  private var gridView: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        filterBar
        if let error { Text(error).foregroundStyle(.red) }
        if let list {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 14) {
            ForEach(list.cards) { card in
              NavigationLink(value: card.key) { CardTile(card: card) }.buttonStyle(.plain)
            }
          }
          totals(list).frame(maxWidth: .infinity)
        }
      }
      .padding(.horizontal)
    }
    .refreshable { await load() }
  }

  /// No pull-to-refresh here: it would let the carousel move up and down as you swipe.
  private var carouselView: some View {
    VStack(spacing: 0) {
      filterBar.padding(.horizontal)
      if let error { Text(error).foregroundStyle(.red) }
      if let list {
        if list.cards.isEmpty { ContentUnavailableView("No cards", systemImage: "rectangle.stack") } else { CardCarousel(cards: list.cards.map(CarouselCard.init)) }
      }
    }
  }

  @ViewBuilder private var filterBar: some View {
    if filter.active > 0 {
      HStack { Text("\(filter.active) filter\(filter.active == 1 ? "" : "s")"); Spacer(); Button("Clear") { filter = CardFilter() } }
        .font(.footnote).foregroundStyle(.secondary)
    }
  }

  private func totals(_ list: CardList) -> some View {
    Text("\(plural(list.matched, "card", "cards")) · \(plural(list.cardCount, "copy", "copies")) · \(usd(list.marketValue))")
      .font(.footnote).foregroundStyle(.secondary)
  }

  /// Exports the cards shown (the same filters, and only the copies they pick).
  private func exportShown(_ format: String = "csv") async {
    var query = "q=\(q(text))&sort=\(sort)&dir=\(descending ? "desc" : "asc")"
    if !filter.query.isEmpty { query += "&" + filter.query }
    do { exported = try await saveExport(model: model, format: format, query: query) } catch { self.error = error.localizedDescription }
  }

  private func load() async {
    var query = "q=\(q(text))&sort=\(sort)&dir=\(descending ? "desc" : "asc")"
    if !filter.query.isEmpty { query += "&" + filter.query }
    do {
      list = try await model.core.get(model.gamePath("/cards?\(query)"))
      selected.formIntersection(Set(list?.cards.map(\.key) ?? []))
      error = nil
    } catch is CancellationError {
    } catch { self.error = error.localizedDescription }
  }
}

/// The filters: what the collection holds to choose from (GET /filters, /lots).
struct FilterSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Binding var filter: CardFilter
  @State private var choices: Filters?
  @State private var lots: [Lot] = []

  var body: some View {
    NavigationStack {
      Form {
        if let c = choices {
          Section {
            Picker("Set", selection: $filter.set) { Text("Any").tag(""); ForEach(c.sets, id: \.Code) { Text($0.Label).tag($0.Code) } }
            Picker("Rarity", selection: $filter.rarity) { Text("Any").tag(""); ForEach(c.rarities, id: \.self) { Text($0.capitalized).tag($0) } }
            Picker("Finish", selection: $filter.finish) { Text("Any").tag(""); ForEach(c.finishes, id: \.self) { Text(finishName($0)).tag($0) } }
            Picker("Condition", selection: $filter.condition) { Text("Any").tag(""); ForEach(c.conditions, id: \.self) { Text($0).tag($0) } }
            Picker("Purchase", selection: $filter.lot) {
              Text("Any").tag(""); Text("In no lot").tag("none")
              ForEach(lots) { Text("📦 \($0.name)").tag($0.id) }
            }
          }
          Section("Card") {
            if let types = c.cardTypes, !types.isEmpty {
              Picker("Card type", selection: extra("card_type")) { Text("Any").tag(""); ForEach(types, id: \.self) { Text($0).tag($0) } }
            } else {
              TextField("Card type (e.g. Trainer)", text: extra("card_type")).textInputAutocapitalization(.never)
            }
            ForEach(c.filters ?? [], id: \.self) { f in
              Picker(f.Name, selection: extra("f.\(f.Name)")) {
                Text("Any").tag("")
                ForEach(f.Options, id: \.self) { Text(optionName(f.Name, $0)).tag($0) }
              }
            }
            if let langs = c.languages, langs.count > 1 {
              Picker("Language", selection: extra("language")) { Text("Any").tag(""); ForEach(langs, id: \.self) { Text($0.name).tag($0.code) } }
            }
          }
          Section {
            ForEach(c.tags, id: \.self) { t in
              Button {
                if let i = filter.tags.firstIndex(of: t) { filter.tags.remove(at: i) } else { filter.tags.append(t) }
              } label: {
                HStack { Text(t).foregroundStyle(.primary); Spacer(); if filter.tags.contains(t) { Image(systemName: "checkmark") } }
              }
            }
            if filter.tags.count > 1 { Toggle("Any of them (not all)", isOn: $filter.anyTag) }
            Toggle("A purchase with no tags", isOn: $filter.untagged)
          } header: { Text("Tags") }
          Section("Price each") {
            TextField("From", text: $filter.priceMin).keyboardType(.decimalPad)
            TextField("To", text: $filter.priceMax).keyboardType(.decimalPad)
            Toggle("No market price", isOn: $filter.unpriced)
            Toggle("No price paid", isOn: $filter.noPricePaid)
          }
        } else {
          ProgressView()
        }
      }
      .navigationTitle("Filter")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Clear") { filter = CardFilter() } }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .task {
        choices = try? await model.core.get(model.gamePath("/filters"))
        lots = (try? await model.core.get(model.gamePath("/lots"), as: [Lot].self)) ?? []
      }
    }
  }
}

extension FilterSheet {
  /// One of the filters kept by its GET /cards parameter ("" for any).
  func extra(_ key: String) -> Binding<String> {
    Binding(get: { filter.extra[key] ?? "" }, set: { v in
      let v = v.trimmingCharacters(in: .whitespaces)
      if v.isEmpty { filter.extra[key] = nil } else { filter.extra[key] = v }
    })
  }

  /// A filter's choice as players say it: Magic's colour letters by name.
  func optionName(_ filter: String, _ option: String) -> String {
    guard filter.hasPrefix("Color") else { return option }
    return ["W": "White", "U": "Blue", "B": "Black", "R": "Red", "G": "Green"][option] ?? option
  }
}

enum BulkAction: String, Identifiable { case addTag, removeTag, lot, delete; var id: String { rawValue } }

/// One change to several cards (POST /bulk, or POST /lots/cards for a lot).
struct BulkSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let action: BulkAction
  let keys: [String]
  let done: () -> Void
  @State private var tag = ""
  @State private var known: [String] = []
  @State private var lots: [Lot] = []
  @State private var lot = ""
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        switch action {
        case .addTag, .removeTag:
          Section {
            TextField("Tag", text: $tag).textInputAutocapitalization(.never)
            ForEach(known.filter { tag.isEmpty || $0.lowercased().contains(tag.lowercased()) }.prefix(20), id: \.self) { k in
              Button(k) { tag = k }
            }
          } footer: { Text(action == .addTag ? "Added to every purchase of the \(plural(keys.count, "card", "cards"))." : "Taken off every purchase of the \(plural(keys.count, "card", "cards")).") }
        case .lot:
          Picker("Lot", selection: $lot) {
            Text("Choose…").tag("")
            ForEach(lots.filter(\.open)) { Text("📦 \($0.name)").tag($0.id) }
          }
          Text("Their copies in no lot move into it, at its date; its price is shared among them.").foregroundStyle(.secondary)
        case .delete:
          Text("Delete every copy of the \(plural(keys.count, "card", "cards"))? A backup is taken first, so it can be undone in Backups.")
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(action == .delete ? "Delete" : "Apply", role: action == .delete ? .destructive : nil) { Task { await apply() } }
            .disabled((action == .addTag || action == .removeTag) && tag.trimmingCharacters(in: .whitespaces).isEmpty || action == .lot && lot.isEmpty)
        }
      }
      .task {
        known = (try? await model.core.get(model.gamePath("/filters"), as: Filters.self))?.tags ?? []
        lots = (try? await model.core.get(model.gamePath("/lots"), as: [Lot].self)) ?? []
      }
    }
    .presentationDetents([.medium, .large])
  }

  private var title: String {
    switch action {
    case .addTag: "Add a tag"
    case .removeTag: "Remove a tag"
    case .lot: "Put in a lot"
    case .delete: "Delete"
    }
  }

  private func apply() async {
    do {
      let t = tag.trimmingCharacters(in: .whitespaces)
      switch action {
      case .addTag: try await model.core.send("POST", model.gamePath("/bulk"), ["keys": JSONValue.array(keys.map { .string($0) }), "add_tags": .array([.string(t)])])
      case .removeTag: try await model.core.send("POST", model.gamePath("/bulk"), ["keys": JSONValue.array(keys.map { .string($0) }), "remove_tags": .array([.string(t)])])
      case .delete: try await model.core.send("POST", model.gamePath("/bulk"), ["keys": JSONValue.array(keys.map { .string($0) }), "delete": .bool(true)])
      case .lot:
        struct Body: Encodable { struct C: Encodable { let key: String }; let cards: [C] }
        try await model.core.send("POST", model.gamePath("/lots/cards?id=\(q(lot))"), Body(cards: keys.map { .init(key: $0) }))
      }
      model.changed()
      dismiss()
      done()
    } catch { self.error = error.localizedDescription }
  }
}

struct CardRow: View {
  let card: Card

  var body: some View {
    HStack(spacing: 12) {
      Thumb(uri: card.image_uri)
      VStack(alignment: .leading, spacing: 2) {
        Text(card.name).font(.body.weight(.medium)).lineLimit(1)
        Text("\(card.set.uppercased()) \(card.collector_number) · \(card.set_name)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        Text(usd(card.market_value)).font(.callout.monospacedDigit())
        Text("×\(card.copy_count)").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

/// A card's small picture.
struct Thumb: View {
  @Environment(AppModel.self) private var model
  let uri: String
  var width: CGFloat = 34

  var body: some View {
    // Settings → Show pictures in lists.
    if model.settings.show_images {
      CardImage(url: smallImage(uri))
        .frame(width: width, height: width * 680 / 488)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
  }
}

/// How Cards shows the collection.
enum CardsLayout: String, CaseIterable {
  case list, grid, carousel

  var name: String {
    switch self {
    case .list: "List"
    case .grid: "Thumbnails"
    case .carousel: "Carousel"
    }
  }

  var icon: String {
    switch self {
    case .list: "list.bullet"
    case .grid: "square.grid.3x3"
    case .carousel: "rectangle.stack"
    }
  }
}

/// A card in the thumbnails grid: its picture, with how many copies and their value.
struct CardTile: View {
  let card: Card

  var body: some View {
    VStack(spacing: 3) {
      CardImage(url: URL(string: card.image_uri))
        .aspectRatio(488.0 / 680.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .topTrailing) {
          if card.copy_count > 1 {
            Text("×\(card.copy_count)").font(.caption2.weight(.bold)).padding(.horizontal, 5).padding(.vertical, 2)
              .background(.black.opacity(0.7), in: Capsule()).foregroundStyle(.white).padding(4)
          }
        }
      Text(usd(card.market_value)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
    }
  }
}
