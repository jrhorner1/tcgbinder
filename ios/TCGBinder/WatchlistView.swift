// Watchlist: cards whose price you follow, with an alert when it moves enough (Home
// shows it, and the phone posts a notification).

import SwiftUI
import UserNotifications

struct WatchlistView: View {
  @Environment(AppModel.self) private var model
  @State private var watches: [Watch] = []
  @State private var editing: Watch?
  @State private var error: String?

  var body: some View {
    List {
      ForEach(watches) { w in
        Button { editing = w } label: { WatchRow(watch: w) }
          .swipeActions {
            Button("Stop", role: .destructive) { Task { await act(w, nil) } }
            Button("Reset") { Task { await act(w, ["action": .string("reset")]) } }.tint(.blue)
          }
      }
      if watches.isEmpty && error == nil {
        Text("Watch a card from its page or from a search (press and hold a result). You'll be told when its price moves.").foregroundStyle(.secondary)
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .navigationTitle("Watchlist")
    .sheet(item: $editing) { w in WatchSheet(card: w.card, watch: w) }
    .task(id: model.revision) {
      do { watches = try await model.core.get(model.gamePath("/watchlist")); error = nil } catch { self.error = error.localizedDescription }
    }
  }

  /// Stops watching (nil) or sends a change to the watch.
  private func act(_ w: Watch, _ body: [String: JSONValue]?) async {
    do {
      if let body { try await model.core.send("PUT", model.gamePath("/watchlist?key=\(q(w.key))"), body) } else { _ = try await model.core.request("DELETE", model.gamePath("/watchlist?key=\(q(w.key))")) }
      model.changed()
    } catch { self.error = error.localizedDescription }
  }
}

struct WatchRow: View {
  let watch: Watch

  var body: some View {
    HStack(spacing: 12) {
      Thumb(uri: watch.card.image_uri)
      VStack(alignment: .leading, spacing: 2) {
        Text(watch.card.name).foregroundStyle(.primary).lineLimit(1)
        Text("\(watch.card.set.uppercased()) \(watch.card.collector_number) · \(finishName(watch.finish)) · \(ruleText(watch.rule))").font(.caption).foregroundStyle(.secondary)
        if let t = watch.triggered { Text("🔔 \(usd(t.price)) on \(t.date)").font(.caption).foregroundStyle(.orange) }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 2) {
        if let p = watch.price { Text(usd(p)).font(.callout.monospacedDigit()) }
        if let c = watch.changePercent { Text(String(format: "%+.1f%%", c)).font(.caption).foregroundStyle(c >= 0 ? .green : .red) }
      }
    }
  }
}

func ruleText(_ r: Watch.Rule) -> String {
  switch r.kind {
  case "above": "above \(usd(r.value))"
  case "below": "below \(usd(r.value))"
  default: "moves \(Int(r.value))%"
  }
}

/// Watching a card, or changing when its alert goes off.
struct WatchSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  let card: CatalogCard
  var watch: Watch? = nil
  @State private var finish = ""
  @State private var kind = "percent"
  @State private var value = "20"
  @State private var error: String?

  var body: some View {
    NavigationStack {
      Form {
        if watch == nil {
          Picker("Finish", selection: $finish) { ForEach(card.finishes.isEmpty ? ["nonfoil"] : card.finishes, id: \.self) { Text(finishName($0)).tag($0) } }
        }
        Picker("Tell me when it", selection: $kind) {
          Text("moves by a percentage").tag("percent"); Text("goes above").tag("above"); Text("goes below").tag("below")
        }
        TextField(kind == "percent" ? "Percent" : "Price", text: $value).keyboardType(.decimalPad)
        if let p = card.market?[finish], p > 0 { Text("Now \(usd(p))").foregroundStyle(.secondary) }
        if let t = watch?.triggered {
          Section { Button("Dismiss the alert (\(usd(t.price)) on \(t.date))") { Task { await send(["action": .string("dismiss")]) } } }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
      .navigationTitle(watch == nil ? "Watch \(card.name)" : card.name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button(watch == nil ? "Watch" : "Save") { Task { await save() } } }
      }
      .onAppear {
        finish = watch?.finish ?? card.finishes.first ?? "nonfoil"
        if let r = watch?.rule { kind = r.kind; value = r.kind == "percent" ? String(Int(r.value)) : String(format: "%.2f", r.value) }
      }
    }
    .presentationDetents([.medium])
  }

  private func save() async {
    let rule = Watch.Rule(kind: kind, value: Double(value.replacingOccurrences(of: ",", with: ".")) ?? 20)
    let ruleJSON: JSONValue = .object(["kind": .string(rule.kind), "value": .number(rule.value)])
    if watch != nil { await send(["rule": ruleJSON]); return }
    struct Body: Encodable { let card: CatalogCard; let finish: String; let rule: Watch.Rule }
    do {
      try await model.core.send("POST", model.gamePath("/watchlist"), Body(card: card, finish: finish, rule: rule))
      // Alerts arrive as notifications: ask once, when the first card is watched.
      _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
      model.changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }

  private func send(_ body: [String: JSONValue]) async {
    guard let watch else { return }
    do {
      try await model.core.send("PUT", model.gamePath("/watchlist?key=\(q(watch.key))"), body)
      model.changed()
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}
