// Cards: the collection as a list, searched and sorted, each card opening its page.

import SwiftUI

struct CardsView: View {
  @Environment(AppModel.self) private var model
  @State private var list: CardList?
  @State private var text = ""
  @State private var sort = "name"
  @State private var error: String?

  private let orders = [("name", "Name"), ("value", "Value"), ("set", "Set, newest first"), ("quantity", "How many")]

  var body: some View {
    NavigationStack {
      List {
        if let list {
          Section {
            ForEach(list.cards) { card in
              NavigationLink(value: card.key) { CardRow(card: card) }
            }
          } footer: {
            Text("\(plural(list.matched, "card", "cards")) · \(plural(list.cardCount, "copy", "copies")) · \(usd(list.marketValue))")
          }
        } else if let error {
          Text(error).foregroundStyle(.red)
        }
      }
      .listStyle(.plain)
      .navigationTitle("Cards")
      .navigationDestination(for: String.self) { key in CardView(key: key) }
      .searchable(text: $text, prompt: "Name, set, number or tag")
      .toolbar {
        Menu {
          Picker("Order", selection: $sort) { ForEach(orders, id: \.0) { Text($0.1).tag($0.0) } }
        } label: { Label("Order", systemImage: "arrow.up.arrow.down") }
      }
      .refreshable { await load() }
      .task(id: "\(model.revision)|\(text)|\(sort)") {
        try? await Task.sleep(for: .milliseconds(text.isEmpty ? 0 : 250)) // typing
        await load()
      }
    }
  }

  private func load() async {
    let dir = sort == "name" ? "asc" : "desc"
    do {
      list = try await model.core.get(model.gamePath("/cards?q=\(q(text))&sort=\(sort)&dir=\(dir)"))
      error = nil
    } catch is CancellationError {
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
  let uri: String
  var width: CGFloat = 34

  var body: some View {
    AsyncImage(url: smallImage(uri)) { phase in
      switch phase {
      case .success(let image): image.resizable().aspectRatio(contentMode: .fill)
      default: Color.secondary.opacity(0.15) // loading, or no picture

      }
    }
    .frame(width: width, height: width * 680 / 488)
    .clipShape(RoundedRectangle(cornerRadius: 3))
  }
}
