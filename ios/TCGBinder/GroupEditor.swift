// Changing one group of a card's copies: finish, condition, price paid, date, lot and
// tags, for all of its copies or only some (which splits them off). Also Sell and
// Delete. Saving sends the card's purchases (PUT /card), as the desktop table does.

import SwiftUI

struct GroupEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let card: Card
  let index: Int
  /// Saves the card's new purchases.
  let save: ([Purchase]) -> Void

  @State private var edited: Purchase
  /// How many of the group's copies the changes apply to.
  @State private var some: Int
  @State private var paid: String
  @State private var dated: Bool
  @State private var date: Date
  @State private var lots: [Lot] = []
  @State private var known: [String] = []
  @State private var newTag = ""
  @State private var selling = false
  @State private var confirmDelete = false

  init(card: Card, index: Int, save: @escaping ([Purchase]) -> Void) {
    self.card = card
    self.index = index
    self.save = save
    let p = card.purchases[index]
    _edited = State(initialValue: p)
    _some = State(initialValue: p.quantity)
    _paid = State(initialValue: p.price_paid > 0 ? String(format: "%.2f", p.price_paid) : "")
    _dated = State(initialValue: !p.acquired_date.isEmpty)
    _date = State(initialValue: parseDate(p.acquired_date) ?? Date())
  }

  private var original: Purchase { card.purchases[index] }
  private var inLot: Bool { !edited.lot.isEmpty }
  private var userTags: [String] { edited.tags.filter { !$0.hasPrefix("lot:") } }

  var body: some View {
    NavigationStack {
      Form {
        if original.quantity > 1 {
          Section {
            Stepper("Change \(some) of \(original.quantity)", value: $some, in: 1...original.quantity)
          } footer: {
            if some < original.quantity { Text("The \(plural(some, "copy", "copies")) changed become a group of their own.") }
          }
        }
        Section {
          Picker("Finish", selection: $edited.finish) {
            ForEach(card.finishes.isEmpty ? ["nonfoil"] : card.finishes, id: \.self) { Text(finishName($0)).tag($0) }
          }
          Picker("Condition", selection: $edited.condition) {
            ForEach(["NM", "LP", "MP", "HP", "DMG"], id: \.self) { Text($0).tag($0) }
          }
        }
        Section {
          Picker("Purchase", selection: $edited.lot) {
            Text("Bought on its own").tag("")
            ForEach(lots.filter { $0.open || $0.id == original.lot }) { l in Text("📦 \(l.name)").tag(l.id) }
            if !original.lot.isEmpty && !lots.contains(where: { $0.id == original.lot }) { Text("📦 a deleted lot").tag(original.lot) }
          }
          TextField("Price paid each", text: $paid).keyboardType(.decimalPad).disabled(inLot)
          Toggle("Acquired date", isOn: $dated).disabled(inLot)
          if dated { DatePicker("Acquired", selection: $date, displayedComponents: .date).disabled(inLot) }
        } footer: {
          if inLot { Text("A lot's price is shared among its cards, and its date is the lot's.") }
        }
        Section("Tags") {
          ForEach(userTags, id: \.self) { t in Text(t) }
            .onDelete { rows in
              let gone = Set(rows.map { userTags[$0] })
              edited.tags.removeAll { gone.contains($0) }
            }
          HStack {
            TextField("Add a tag", text: $newTag).textInputAutocapitalization(.never).onSubmit(addTag)
            Button("Add", action: addTag).disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
          }
          let typed = newTag.trimmingCharacters(in: .whitespaces).lowercased()
          let offered = known.filter { k in !edited.tags.contains(where: { $0.lowercased() == k.lowercased() }) && (typed.isEmpty || k.lowercased().contains(typed)) }
          if !offered.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack {
                ForEach(offered.prefix(12), id: \.self) { k in
                  Button(k) { edited.tags.append(k); newTag = "" }.buttonStyle(.bordered).controlSize(.small)
                }
              }
            }
          }
        }
        Section {
          Button("Sell…") { selling = true }
          Button("Delete \(plural(some, "copy", "copies"))", role: .destructive) { confirmDelete = true }
        }
      }
      .navigationTitle("\(finishName(original.finish)) · \(original.condition)")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Save") { commit(); dismiss() } }
      }
      .confirmationDialog("Delete \(plural(some, "copy", "copies")) of \(card.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
        Button("Delete", role: .destructive) { delete(); dismiss() }
      }
      .sheet(isPresented: $selling) {
        SellSheet(card: card, purchase: original) { model.changed(); dismiss() }
      }
      .task {
        lots = (try? await model.core.get(model.gamePath("/lots"), as: [Lot].self)) ?? []
        known = (try? await model.core.get(model.gamePath("/filters"), as: Filters.self))?.tags ?? []
      }
    }
  }

  private func addTag() {
    let t = newTag.trimmingCharacters(in: .whitespaces)
    guard !t.isEmpty, !edited.tags.contains(where: { $0.lowercased() == t.lowercased() }) else { newTag = ""; return }
    // The collection's spelling of a tag it already has.
    edited.tags.append(known.first { $0.lowercased() == t.lowercased() } ?? t)
    newTag = ""
  }

  /// The card's purchases with this group's changes: all its copies, or `some` split off.
  private func commit() {
    var p = edited
    if !inLot {
      p.price_paid = Double(paid.replacingOccurrences(of: ",", with: ".")) ?? 0
      p.acquired_date = dated ? localDate(date) : ""
    }
    var purchases = card.purchases
    if some < original.quantity {
      purchases[index].quantity = original.quantity - some
      p.quantity = some
      purchases.append(p)
    } else {
      purchases[index] = p
    }
    save(purchases)
  }

  private func delete() {
    var purchases = card.purchases
    purchases[index].quantity -= some
    save(purchases.filter { $0.quantity > 0 })
  }
}

/// Selling copies from one group: the sale is recorded, then they leave the collection.
struct SellSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let card: Card
  let purchase: Purchase
  let done: () -> Void
  @State private var quantity = 1
  @State private var each = ""
  @State private var fees = ""
  @State private var note = ""
  @State private var date = Date()
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Stepper("Copies: \(quantity) of \(purchase.quantity)", value: $quantity, in: 1...max(1, purchase.quantity))
          TextField("Sold for, each", text: $each).keyboardType(.decimalPad)
          TextField("Fees, for the whole sale", text: $fees).keyboardType(.decimalPad)
          DatePicker("Date", selection: $date, displayedComponents: .date)
          TextField("Note", text: $note)
        } footer: {
          if let m = purchase.market, m > 0 { Text("Worth \(usd(m)) each") }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle("Sell \(card.name)")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Sell") { Task { await sell() } } }
      }
    }
  }

  private func sell() async {
    struct Body: Encodable {
      let finish: String; let condition: String; let price_paid: Double; let acquired_date: String; let tags: [String]
      let quantity: Int; let sale_each: Double; let date: String; let fees: Double; let sale_note: String
    }
    let money = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    let body = Body(finish: purchase.finish, condition: purchase.condition, price_paid: purchase.price_paid, acquired_date: purchase.acquired_date,
                    tags: purchase.tags, quantity: quantity, sale_each: money(each), date: localDate(date), fees: money(fees), sale_note: note)
    do {
      try await model.core.send("POST", model.gamePath("/card/sell?key=\(q(card.key))"), body)
      dismiss()
      done()
    } catch { self.error = error.localizedDescription }
  }
}

/// A stored day (2026-11-29) as a date, in this device's time zone.
func parseDate(_ s: String) -> Date? {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.timeZone = .current
  f.dateFormat = "yyyy-MM-dd"
  return f.date(from: s)
}
