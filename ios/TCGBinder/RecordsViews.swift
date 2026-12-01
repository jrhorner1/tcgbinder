// Sales, sealed product and backups: the records kept beside the collection.

import SwiftUI

// MARK: Sales

struct SalesView: View {
  @Environment(AppModel.self) private var model
  @State private var data: Sales?
  @State private var year = ""
  @State private var error: String?

  struct Totals: Decodable { let sales: Int; let copies: Int; let proceeds: Double; let fees: Double; let cost: Double; let gain: Double; let unknownCostCopies: Int }
  struct SaleCard: Decodable { let name: String; let set: String; let collector_number: String; let image_uri: String? }
  struct Sale: Decodable, Identifiable {
    let id: String; let date: String; let card: SaleCard; let finish: String; let condition: String; let quantity: Int
    let sale_each: Double; let proceeds: Double; let gain: Double?; let note: String?
  }
  struct Sales: Decodable { let sales: [Sale]; let totals: Totals; let years: [JSONValue] }

  var body: some View {
    List {
      if let d = data {
        Section {
          LabeledContent("Sales", value: "\(d.totals.sales) (\(plural(d.totals.copies, "copy", "copies")))")
          LabeledContent("Proceeds", value: usd(d.totals.proceeds))
          LabeledContent("Fees", value: usd(d.totals.fees))
          LabeledContent("Gain") { Text(usd(d.totals.gain)).foregroundStyle(d.totals.gain >= 0 ? .green : .red) }
          if d.totals.unknownCostCopies > 0 { Text("\(plural(d.totals.unknownCostCopies, "copy", "copies")) had no price paid, so they're left out of the gain.").font(.caption).foregroundStyle(.secondary) }
        }
        Section {
          ForEach(d.sales) { s in
            HStack(spacing: 12) {
              if let u = s.card.image_uri { Thumb(uri: u) }
              VStack(alignment: .leading, spacing: 2) {
                Text("\(s.quantity) × \(s.card.name)").lineLimit(1)
                Text("\(s.date) · \(s.card.set.uppercased()) \(s.card.collector_number) · \(finishName(s.finish)) · \(s.condition)").font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              VStack(alignment: .trailing, spacing: 2) {
                Text(usd(s.proceeds)).font(.callout.monospacedDigit())
                if let g = s.gain { Text((g >= 0 ? "+" : "") + usd(g)).font(.caption).foregroundStyle(g >= 0 ? .green : .red) }
              }
            }
            .swipeActions {
              Button("Delete", role: .destructive) { Task { await delete(s, restore: false) } }
              Button("Undo the sale") { Task { await delete(s, restore: true) } }.tint(.blue)
            }
          }
        }
        if d.sales.isEmpty { Text("Sell copies from a card's page (tap a group of copies, then Sell…).").foregroundStyle(.secondary) }
      } else if let error { Text(error).foregroundStyle(.red) } else { ProgressView() }
    }
    .navigationTitle("Sales")
    .toolbar {
      if let years = data?.years, !years.isEmpty {
        Menu {
          Picker("Year", selection: $year) {
            Text("All years").tag("")
            ForEach(years.compactMap { if case .number(let n) = $0 { String(Int(n)) } else if case .string(let s) = $0 { s } else { nil } }, id: \.self) { Text($0).tag($0) }
          }
        } label: { Label(year.isEmpty ? "All years" : year, systemImage: "calendar") }
      }
    }
    .task(id: "\(model.revision)|\(year)") {
      do { data = try await model.core.get(model.gamePath("/sales" + (year.isEmpty ? "" : "?year=\(year)"))); error = nil } catch { self.error = error.localizedDescription }
    }
  }

  private func delete(_ s: Sale, restore: Bool) async {
    do { _ = try await model.core.request("DELETE", model.gamePath("/sales?id=\(q(s.id))\(restore ? "&restore=1" : "")")); model.changed() } catch { self.error = error.localizedDescription }
  }
}

// MARK: Sealed product

struct SealedItem: Codable, Identifiable, Hashable {
  var id: String?
  var product_uuid: String?
  var name: String
  var set: String?
  var category: String?
  var subtype: String?
  var quantity: Int
  var price_paid: Double?
  var acquired_date: String?
  var value: Double?
  var value_date: String?
  var note: String?
  var valueStale: Bool?
  var gain: Double?
}

struct SealedView: View {
  @Environment(AppModel.self) private var model
  @State private var data: Sealed?
  @State private var editing: SealedItem?
  @State private var error: String?

  struct Totals: Decodable { let items: Int; let paid: Double; let value: Double; let unvalued: Int; let stale: Int }
  struct Sealed: Decodable { let items: [SealedItem]; let totals: Totals }

  var body: some View {
    List {
      if let d = data {
        Section {
          LabeledContent("Items", value: d.totals.items.formatted())
          LabeledContent("Paid", value: usd(d.totals.paid))
          LabeledContent("Worth") { Text(usd(d.totals.value)).foregroundStyle(.blue) }
          if d.totals.unvalued + d.totals.stale > 0 { Text("\(d.totals.unvalued) without a value, \(d.totals.stale) valued over 90 days ago. Sealed product isn't priced automatically.").font(.caption).foregroundStyle(.secondary) }
        }
        Section {
          ForEach(d.items) { i in
            Button { editing = i } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text("\(i.quantity) × \(i.name)").foregroundStyle(.primary).lineLimit(2)
                  Text([i.set?.uppercased(), i.category, i.acquired_date].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                  if let v = i.value { Text(usd(v)).font(.callout.monospacedDigit()).foregroundStyle(i.valueStale == true ? .orange : .primary) }
                  if let g = i.gain { Text((g >= 0 ? "+" : "") + usd(g)).font(.caption).foregroundStyle(g >= 0 ? .green : .red) }
                }
              }
            }
            .swipeActions { Button("Delete", role: .destructive) { Task { await delete(i) } } }
          }
        }
      } else if let error { Text(error).foregroundStyle(.red) } else { ProgressView() }
    }
    .navigationTitle("Sealed product")
    .toolbar { Button { editing = SealedItem(name: "", quantity: 1) } label: { Label("Add", systemImage: "plus") } }
    .sheet(item: $editing) { i in SealedForm(item: i) }
    .task(id: model.revision) {
      do { data = try await model.core.get(model.gamePath("/sealed")); error = nil } catch { self.error = error.localizedDescription }
    }
  }

  private func delete(_ i: SealedItem) async {
    guard let id = i.id else { return }
    do { _ = try await model.core.request("DELETE", model.gamePath("/sealed?id=\(q(id))")); model.changed() } catch { self.error = error.localizedDescription }
  }
}

/// Adding or changing a sealed item: what it is, what you paid, what it's worth now.
struct SealedForm: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State var item: SealedItem
  @State private var paid = ""
  @State private var value = ""
  @State private var dated = Date()
  @State private var products: [Product] = []
  @State private var setCode = ""
  @State private var error: String?

  struct Product: Decodable, Identifiable { let uuid: String; let name: String; let set: String; let category: String?; let subtype: String?; var id: String { uuid } }
  struct Products: Decodable { let products: [Product] }

  init(item: SealedItem) { _item = State(initialValue: item) }

  var body: some View {
    NavigationStack {
      Form {
        if item.id == nil {
          Section {
            HStack {
              TextField("Set code (e.g. M19)", text: $setCode).textInputAutocapitalization(.characters)
              Button("Find") { Task { await find() } }.disabled(setCode.isEmpty)
            }
            ForEach(products) { p in
              Button(p.name) { item.name = p.name; item.product_uuid = p.uuid; item.set = p.set; item.category = p.category; item.subtype = p.subtype; products = [] }
            }
          } header: { Text("Find the product") } footer: { Text("Or type its name below.") }
        }
        Section {
          TextField("Name", text: $item.name)
          Stepper("Quantity: \(item.quantity)", value: $item.quantity, in: 1...999)
          TextField("Paid each", text: $paid).keyboardType(.decimalPad)
          DatePicker("Bought", selection: $dated, displayedComponents: .date)
        }
        Section {
          TextField("Worth now, each", text: $value).keyboardType(.decimalPad)
        } footer: { Text("Look it up on TCGplayer or eBay; changing it dates it today.") }
        Section { TextField("Note", text: Binding(get: { item.note ?? "" }, set: { item.note = $0 }), axis: .vertical) }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(item.id == nil ? "Add sealed product" : item.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty) }
      }
      .onAppear {
        paid = item.price_paid.map { String(format: "%.2f", $0) } ?? ""
        value = item.value.map { String(format: "%.2f", $0) } ?? ""
        dated = item.acquired_date.flatMap(parseDate) ?? Date()
      }
    }
  }

  private func find() async {
    do { products = try await model.core.get(model.gamePath("/sealed/products?set=\(q(setCode.lowercased()))"), as: Products.self).products } catch { self.error = error.localizedDescription }
  }

  private func save() async {
    let money = { (s: String) -> Double? in s.isEmpty ? nil : Double(s.replacingOccurrences(of: ",", with: ".")) }
    var i = item
    i.price_paid = money(paid)
    let newValue = money(value)
    if newValue != item.value { i.value_date = nil }
    i.value = newValue
    i.acquired_date = localDate(dated)
    i.valueStale = nil
    i.gain = nil
    do {
      if let id = i.id { try await model.core.send("PUT", model.gamePath("/sealed?id=\(q(id))"), i) } else { try await model.core.send("POST", model.gamePath("/sealed"), i) }
      model.changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

// MARK: Backups

struct BackupsView: View {
  @Environment(AppModel.self) private var model
  @State private var backups: [Backup] = []
  @State private var restoring: Backup?
  @State private var message: String?
  @State private var error: String?

  struct Backup: Decodable, Identifiable { let name: String; let date: String; let reason: String; let cards: Int; let size: Int; let lots: Int?; var id: String { name } }

  var body: some View {
    List {
      Section {
        ForEach(backups) { b in
          Button { restoring = b } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(reasonText(b.reason)).foregroundStyle(.primary)
              Text("\(b.date) · \(plural(b.cards, "card", "cards"))" + (b.lots.map { " · \(plural($0, "lot", "lots"))" } ?? " · no lots")).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      } footer: {
        Text("A backup is taken before every import, bulk change, restore and deletion. Restoring one backs up the collection as it is first, so it can be undone.")
      }
      if let message { Text(message).foregroundStyle(.green) }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle("Backups")
    .confirmationDialog("Restore this backup?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), titleVisibility: .visible, presenting: restoring) { b in
      Button("Restore \(b.date)") { Task { await restore(b) } }
    } message: { b in Text("Your collection goes back to \(plural(b.cards, "card", "cards")) as it was \(b.date).") }
    .task(id: model.revision) {
      do { backups = try await model.core.get(model.gamePath("/backups")); error = nil } catch { self.error = error.localizedDescription }
    }
  }

  private func reasonText(_ r: String) -> String {
    switch r {
    case "import": "Before an import"
    case "bulk-edit": "Before a change to several cards"
    case "bulk-delete": "Before deleting cards"
    case "restore": "Before restoring a backup"
    case "merge": "Before merging another device's copy"
    case "move": "Before moving the data folder"
    case "tag-rename": "Before renaming a tag"
    case "tag-delete": "Before deleting a tag"
    case "delete-all": "Before deleting everything"
    case "lot-delete": "Before deleting a lot"
    default: r
    }
  }

  private func restore(_ b: Backup) async {
    struct Reply: Decodable { let cards: Int }
    do {
      let r = try await model.core.send("POST", model.gamePath("/backups/restore"), ["name": b.name], as: Reply.self)
      message = "Restored: \(plural(r.cards, "card", "cards"))."
      model.changed()
    } catch { self.error = error.localizedDescription }
  }
}
