// Lots: purchases of many cards at one price (a bundle, a box, an eBay lot). The list,
// a new lot, and the notice about copies whose lot is gone.

import SwiftUI

struct LotsView: View {
  @Environment(AppModel.self) private var model
  @State private var lots: [Lot] = []
  @State private var lost: [LostLot] = []
  @State private var creating = false
  @State private var error: String?

  var body: some View {
    List {
      if !lost.isEmpty { LostLotsSection(lost: lost) }
      let open = lots.filter(\.open), done = lots.filter { !$0.open }
      if !open.isEmpty { Section("Open") { ForEach(open) { l in NavigationLink { LotView(id: l.id) } label: { LotRow(lot: l) } } } }
      if !done.isEmpty { Section("Finished") { ForEach(done) { l in NavigationLink { LotView(id: l.id) } label: { LotRow(lot: l) } } } }
      if lots.isEmpty && error == nil {
        Text("A lot is cards bought together at one price: a bundle, a box, a binder. Its price is shared among its cards.").foregroundStyle(.secondary)
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle("Lots")
    .toolbar { Button { creating = true } label: { Label("New lot", systemImage: "plus") } }
    .sheet(isPresented: $creating) { LotForm(lot: nil) }
    .refreshable { await load() }
    .task(id: model.revision) { await load() }
  }

  private func load() async {
    do {
      lots = try await model.core.get(model.gamePath("/lots"))
      lost = (try? await model.core.get(model.gamePath("/lots/lost"), as: LostLots.self))?.lots ?? []
      error = nil
    } catch { self.error = error.localizedDescription }
  }
}

struct LotRow: View {
  let lot: Lot

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("📦 \(lot.name)").font(.body.weight(.medium)).lineLimit(1)
      HStack(spacing: 8) {
        Text(lot.progress)
        Text("\(usd(lot.total_paid)) paid")
        Text("worth \(usd(lot.marketValue))")
      }
      .font(.caption).foregroundStyle(.secondary)
    }
  }
}

extension Lot {
  /// "40 of 60 cards", or "40 cards" when counted as entered.
  var progress: String {
    if let expected { return "\(entered) of \(plural(expected, "card", "cards"))" }
    return plural(entered, "card", "cards")
  }
}

struct LostLot: Decodable, Identifiable {
  let id: String
  let cards: Int
  let copies: Int
  let paid: Double
  let first_date: String
  let names: [String]
}

struct LostLots: Decodable { let lots: [LostLot] }

/// Copies marked as bought in a lot that no longer exists: recreate it, or take them out.
struct LostLotsSection: View {
  @Environment(AppModel.self) private var model
  let lost: [LostLot]
  @State private var error: String?

  var body: some View {
    Section {
      ForEach(lost) { l in
        VStack(alignment: .leading, spacing: 6) {
          Text("\(plural(l.copies, "copy", "copies")) (\(l.names.joined(separator: ", "))…) were bought in a lot that's been deleted.")
          HStack {
            Button("Recreate the lot") { Task { await settle(l, "recover") } }.buttonStyle(.bordered)
            Button("Take them out") { Task { await settle(l, "release") } }.buttonStyle(.bordered)
          }
        }
      }
      if let error { Text(error).foregroundStyle(.red) }
    } header: { Text("A deleted lot") }
  }

  private func settle(_ l: LostLot, _ action: String) async {
    struct Body: Encodable { let id: String; let action: String }
    do {
      try await model.core.send("POST", model.gamePath("/lots/lost"), Body(id: l.id, action: action))
      model.changed()
    } catch { self.error = error.localizedDescription }
  }
}

/// A new lot, or changing one: name, price, date, how many cards it holds, how its
/// price is shared.
struct LotForm: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let lot: Lot?
  @State private var name = ""
  @State private var paid = ""
  @State private var date = Date()
  @State private var kind = "as_entered"
  @State private var cards = 60
  @State private var packs = 6
  @State private var perPack = 15
  @State private var extra = 0
  @State private var lands = 0
  @State private var landsShare = false
  @State private var split = "by_value"
  @State private var note = ""
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        if lot == nil && !model.words.presets.isEmpty {
          Section {
            Menu {
              ForEach(model.words.presets, id: \.self) { p in Button(p.label) { fill(p) } }
            } label: { Label("Fill in a product's contents", systemImage: "shippingbox") }
          }
        }
        Section {
          TextField("Name (e.g. a booster box)", text: $name)
          TextField("Total paid", text: $paid).keyboardType(.decimalPad)
          DatePicker("Bought", selection: $date, displayedComponents: .date)
        }
        Section {
          Picker("How many cards", selection: $kind) {
            Text("As I enter them").tag("as_entered")
            Text("A known number").tag("known")
            Text("Packs and extras").tag("bundle")
          }
          switch kind {
          case "known": Stepper("\(cards) cards", value: $cards, in: 1...100_000)
          case "bundle":
            Stepper("\(packs) packs", value: $packs, in: 0...1000)
            Stepper("\(perPack) cards a pack", value: $perPack, in: 1...100)
            Stepper(plural(extra, "extra card", "extra cards"), value: $extra, in: 0...10_000)
            Stepper("\(lands) \(model.words.basics)", value: $lands, in: 0...10_000)
            if lands > 0 { Toggle("\(model.words.basicsTitle) share the cost", isOn: $landsShare) }
          default: EmptyView()
          }
        } footer: {
          if kind != "as_entered" { Text("The lot says how many are still to enter, and finishing it checks.") }
        }
        Section {
          Picker("Price shared", selection: $split) {
            Text("By value").tag("by_value")
            Text("Evenly").tag("even")
          }
        } footer: {
          Text(split == "by_value" ? "Each card's share follows its market price when the lot is finished." : "Every card costs the same.")
        }
        Section { TextField("Note", text: $note, axis: .vertical) }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(lot == nil ? "New lot" : "Change the lot")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button(lot == nil ? "Create" : "Save") { Task { await save() } }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
      .onAppear(perform: fill)
    }
  }

  /// A product's usual contents: packs and extras, its free basic cards not sharing the cost.
  private func fill(_ p: AddWords.Preset) {
    kind = "bundle"
    packs = p.packs; perPack = p.per; extra = p.extra; lands = p.basics; landsShare = false
    if name.trimmingCharacters(in: .whitespaces).isEmpty { name = p.label }
  }

  /// The form starts from the lot being changed (a new one, from the game's pack size).
  private func fill() {
    guard let lot else { perPack = model.words.cardsPerPack; return }
    name = lot.name
    paid = String(format: "%.2f", lot.total_paid)
    date = parseDate(lot.acquired_date) ?? Date()
    split = lot.split
    note = lot.note ?? ""
    if case .object(let c) = lot.count, case .string(let k) = c["kind"] {
      kind = k
      let n = { (key: String) -> Int in if case .number(let v) = c[key] { return Int(v) } else { return 0 } }
      cards = max(1, n("cards"))
      packs = n("packs"); perPack = max(1, n("cards_per_pack")); extra = n("extra_cards"); lands = n("lands")
      if case .bool(let b) = c["lands_share_cost"] { landsShare = b }
    }
  }

  private func save() async {
    var count: [String: JSONValue] = ["kind": .string(kind)]
    if kind == "known" { count["cards"] = .number(Double(cards)) }
    if kind == "bundle" {
      count["packs"] = .number(Double(packs)); count["cards_per_pack"] = .number(Double(perPack))
      count["extra_cards"] = .number(Double(extra)); count["lands"] = .number(Double(lands))
      count["lands_share_cost"] = .bool(landsShare && lands > 0)
    }
    let body: [String: JSONValue] = [
      "name": .string(name.trimmingCharacters(in: .whitespaces)),
      "total_paid": .number(Double(paid.replacingOccurrences(of: ",", with: ".")) ?? 0),
      "acquired_date": .string(localDate(date)), "count": .object(count), "split": .string(split), "note": .string(note),
    ]
    do {
      if let lot {
        try await model.core.send("PUT", model.gamePath("/lots?id=\(q(lot.id))"), body)
      } else {
        try await model.core.send("POST", model.gamePath("/lots"), body)
      }
      model.changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
