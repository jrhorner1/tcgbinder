// Tags: every tag with what it holds; a tag opens its cards. Swipe to rename or delete.

import SwiftUI

struct TagsView: View {
  @Environment(AppModel.self) private var model
  @State private var tags: [TagTotal] = []
  @State private var untagged: TagTotal?
  @State private var renaming: TagTotal?
  @State private var newName = ""
  @State private var error: String?

  struct TagTotal: Decodable, Identifiable { let name: String?; let cards: Int; let copies: Int; let value: Double; let paid: Double; var id: String { name ?? "" } }
  struct Totals: Decodable { let tags: [TagTotal]; let untagged: TagTotal? }

  var body: some View {
    List {
      ForEach(tags) { t in
        NavigationLink {
          CardsList(title: t.id, filter: CardFilter(tags: [t.id]))
        } label: { row(t.id, t) }
        .swipeActions {
          Button("Delete", role: .destructive) { Task { await delete(t) } }
          Button("Rename") { newName = t.id; renaming = t }.tint(.blue)
        }
      }
      if let untagged {
        NavigationLink { CardsList(title: "Untagged", filter: CardFilter(untagged: true)) } label: { row("No tags", untagged).foregroundStyle(.secondary) }
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle("Tags")
    .alert("Rename \(renaming?.id ?? "")", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
      TextField("New name", text: $newName)
      Button("Rename") { if let t = renaming { Task { await rename(t) } } }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Renaming to a tag that exists joins the two.") }
    .task(id: model.revision) { await load() }
  }

  private func row(_ name: String, _ t: TagTotal) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(name)
      Text("\(plural(t.copies, "copy", "copies")) of \(plural(t.cards, "card", "cards")) · \(usd(t.value))").font(.caption).foregroundStyle(.secondary)
    }
  }

  private func load() async {
    do {
      let r = try await model.core.get(model.gamePath("/tags"), as: Totals.self)
      tags = r.tags
      untagged = r.untagged
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  private func rename(_ t: TagTotal) async {
    do {
      try await model.core.send("PUT", model.gamePath("/tags?name=\(q(t.id))"), ["name": newName.trimmingCharacters(in: .whitespaces)])
      model.changed()
    } catch { self.error = error.localizedDescription }
  }

  private func delete(_ t: TagTotal) async {
    do {
      _ = try await model.core.request("DELETE", model.gamePath("/tags?name=\(q(t.id))"))
      model.changed()
    } catch { self.error = error.localizedDescription }
  }
}
