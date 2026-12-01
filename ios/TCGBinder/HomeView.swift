// Home: what the collection holds, what it cost and is worth, its value over time, its
// sets and its most valuable cards.

import Charts
import SwiftUI

struct HomeView: View {
  @Environment(AppModel.self) private var model
  @State private var home: Home?
  @State private var folder: DataFolder?
  @State private var range = "90D"
  @State private var loadingHistory = false
  @State private var error: String?

  private let ranges = ["30D", "90D", "1Y", "All"]

  var body: some View {
    NavigationStack {
      List {
        if let folder, folder.firstRun, (home?.cards ?? 0) == 0 {
          Section {
            Text("Your collection is kept on this device. To share it with your other devices, choose the folder they use (in iCloud Drive, say) in Settings.")
            NavigationLink("Choose a folder…") { SettingsView(inMore: true) }
          } header: { Text("Welcome to TCG Binder") }
        }
        ForEach(folder?.conflicts?.filter { $0.game == model.game } ?? []) { c in
          Section {
            Text("\(c.name) was saved by another device at the same time as this one." + (c.kind == "collection" ? " Merging adds its cards and copies to yours without counting any twice." : " Merging adds what only it has."))
            HStack {
              Button("Merge it") { Task { await settle(c, "merge") } }.buttonStyle(.borderedProminent)
              Button("Discard it", role: .destructive) { Task { await settle(c, "discard") } }.buttonStyle(.bordered)
            }
          } header: { Text("Another device saved a different version of your \(c.kind)") }
        }
        if let alerts = home?.alerts, !alerts.isEmpty {
          Section("Price alerts") {
            ForEach(alerts) { w in NavigationLink { WatchlistView() } label: { WatchRow(watch: w) } }
          }
        }
        if let home {
          Section {
            LabeledContent("Market value") { Text(usd(home.marketValue)).foregroundStyle(.blue).font(.title3.weight(.semibold)) }
            LabeledContent("Price paid", value: usd(home.pricePaid) + ((home.pricePaidUnknown ?? 0) > 0 ? " (\(home.pricePaidUnknown!) unknown)" : ""))
            let gain = home.marketValue - home.pricePaid
            LabeledContent("Gain / loss") { Text((gain >= 0 ? "+" : "") + usd(gain)).foregroundStyle(gain >= 0 ? .green : .red) }
            if home.hasSales == true, let r = home.realisedThisYear { LabeledContent("Realised this year", value: usd(r)) }
            LabeledContent("Cards", value: "\(home.cards.formatted()) (\(home.uniqueCards.formatted()) unique) in \(plural(home.sets, "set", "sets"))")
          }
          if let chart = home.chart, chart.marketValue.count > 1 {
            Section {
              Picker("Range", selection: $range) { ForEach(ranges, id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
              ValueChart(chart: chart).frame(height: 200)
            } header: { Text("Value over time") } footer: {
              if !chart.estimate.isEmpty { Text("Dashed: an estimate from today's prices, before price history starts.") }
            }
          }
          if home.canLoadHistory == true {
            // "" when it hasn't been loaded.
            let loaded = home.historyLoaded.flatMap { $0.isEmpty ? nil : $0 }
            Section {
              Button(loadingHistory ? "Loading price history…" : loaded == nil ? "Load price history" : "Update price history") { Task { await loadHistory() } }
                .disabled(loadingHistory)
            } footer: {
              Text((loaded.map { "Loaded \($0). " } ?? "") + "About 50 MB from MTGJSON, best over Wi-Fi. It fills in the value chart's past.")
            }
          }
          if let sets = home.bySet, !sets.isEmpty {
            Section("Sets") {
              ForEach(sets.prefix(15)) { s in NavigationLink { SetView(code: s.Code, name: s.Name) } label: { SetRow(set: s) } }
              if sets.count > 15 { NavigationLink("All \(sets.count) sets") { AllSetsView(sets: sets) } }
            }
          }
          if let top = home.topCards, !top.isEmpty {
            Section("Most valuable") {
              ForEach(top) { c in
                HStack(spacing: 12) {
                  Thumb(uri: c.image_uri)
                  VStack(alignment: .leading) { Text(c.name).lineLimit(1); Text("\(c.set.uppercased()) \(c.collector_number)").font(.caption).foregroundStyle(.secondary) }
                  Spacer()
                  if let each = c.raw["each"], case .number(let v) = each { Text(usd(v)).font(.callout.monospacedDigit()) }
                }
              }
            }
          }
          Section { NavigationLink { StatsView() } label: { Label("Statistics", systemImage: "chart.bar") } }
        } else if let error {
          Text(error).foregroundStyle(.red)
        }
      }
      .navigationTitle("Magic: The Gathering")
      .addButton()
      .refreshable { await load() }
      .task(id: "\(model.revision)|\(range)") { await load() }
    }
  }

  private func load() async {
    do {
      home = try await model.core.get(model.gamePath("/home?range=\(range)"))
      folder = try? await model.core.get("/api/data-folder")
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  private func settle(_ c: DataFolder.Conflict, _ what: String) async {
    do { try await model.core.send("POST", model.gamePath("/conflicts/\(what)"), ["name": c.name]); model.changed() } catch { self.error = error.localizedDescription }
  }

  private func loadHistory() async {
    loadingHistory = true
    defer { loadingHistory = false }
    do { _ = try await model.core.request("POST", model.gamePath("/price-history")); model.changed() } catch { self.error = error.localizedDescription }
  }
}

/// Market value and price paid over time.
struct ValueChart: View {
  let chart: Home.Chart

  var body: some View {
    Chart {
      ForEach(chart.estimate) { p in
        if let d = parseDate(p.date) {
          LineMark(x: .value("Date", d), y: .value("Value", p.value), series: .value("Series", "Estimate"))
            .foregroundStyle(.blue.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
      }
      ForEach(chart.marketValue) { p in
        if let d = parseDate(p.date) { LineMark(x: .value("Date", d), y: .value("Value", p.value), series: .value("Series", "Market value")).foregroundStyle(.blue) }
      }
      ForEach(chart.pricePaid) { p in
        if let d = parseDate(p.date) { LineMark(x: .value("Date", d), y: .value("Value", p.value), series: .value("Series", "Price paid")).foregroundStyle(.gray) }
      }
    }
    .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(usd(d)) } } } }
  }
}

struct SetRow: View {
  let set: SetSummary

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(set.Name).lineLimit(1)
        Spacer()
        Text(usd(set.MarketValue)).font(.callout.monospacedDigit())
      }
      if set.Completion >= 0 {
        ProgressView(value: set.Completion) { EmptyView() } currentValueLabel: {
          Text("\(set.Collected) of \(set.Size) · \(Int((set.Completion * 100).rounded()))%").font(.caption)
        }
      } else {
        Text("\(plural(set.UniqueCards, "card", "cards"))").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

struct AllSetsView: View {
  let sets: [SetSummary]
  var body: some View {
    List(sets) { s in NavigationLink { SetView(code: s.Code, name: s.Name) } label: { SetRow(set: s) } }
      .navigationTitle("Sets")
  }
}

/// One set: completion, its cards in the collection, and the cards still missing.
struct SetView: View {
  @Environment(AppModel.self) private var model
  let code: String
  let name: String
  @State private var page: Page?
  @State private var missing: Missing?
  @State private var showMissing = false
  @State private var adding: CatalogCard?
  @State private var error: String?

  struct Page: Decodable { let collected: Int; let size: Int; let completion: Double; let cards: Int; let marketValue: Double; let top: [CatalogCard] }
  struct Missing: Decodable { let missing: [CatalogCard]; let total: Int; let totalCost: Double; let unpriced: Int }

  var body: some View {
    List {
      if let page {
        Section {
          if page.completion >= 0 {
            ProgressView(value: page.completion) { Text("\(page.collected) of \(page.size) collected") } currentValueLabel: { Text("\(Int((page.completion * 100).rounded()))%") }
          }
          LabeledContent("Copies", value: page.cards.formatted())
          LabeledContent("Worth", value: usd(page.marketValue))
          NavigationLink("Its cards in the collection") { CardsList(title: name, filter: CardFilter(set: code)) }
        }
        Section {
          Toggle("Show the cards I'm missing", isOn: $showMissing)
          if showMissing, let missing {
            Text("\(plural(missing.missing.count, "card", "cards")) missing · \(usd(missing.totalCost)) for one of each").font(.caption).foregroundStyle(.secondary)
            ForEach(missing.missing) { c in
              Button { adding = c } label: {
                HStack(spacing: 12) {
                  Thumb(uri: c.image_uri)
                  VStack(alignment: .leading) { Text(c.name).foregroundStyle(.primary).lineLimit(1); Text("#\(c.collector_number)").font(.caption).foregroundStyle(.secondary) }
                  Spacer()
                  if let m = c.market?.values.max(), m > 0 { Text(usd(m)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                }
              }
            }
          }
        }
      } else if let error { Text(error).foregroundStyle(.red) } else { ProgressView() }
    }
    .navigationTitle(name)
    .sheet(item: $adding) { c in AddSheet(card: c, lot: nil) { _ in } }
    .task(id: model.revision) {
      do { page = try await model.core.get(model.gamePath("/set?code=\(q(code))")); error = nil } catch { self.error = error.localizedDescription }
    }
    .task(id: showMissing) {
      if showMissing && missing == nil { missing = try? await model.core.get(model.gamePath("/missing?set=\(q(code))")) }
    }
  }
}

/// Statistics: the collection broken down by rarity, finish, condition, colour and
/// more, by price band, and by month acquired.
struct StatsView: View {
  @Environment(AppModel.self) private var model
  @State private var stats: Stats?
  @State private var error: String?

  struct Row: Decodable, Identifiable { let key: String; let cards: Int; let unique: Int; let value: Double; var id: String { key } }
  struct Breakdown: Decodable, Identifiable { let id: String; let name: String; let param: String?; let rows: [Row] }
  struct Band: Decodable, Identifiable { let label: String; let cards: Int; let value: Double; let share: Double; var id: String { label } }
  struct Month: Decodable, Identifiable { let month: String; let cards: Int; let paid: Double; var id: String { month } }
  struct Stats: Decodable { let breakdowns: [Breakdown]; let bands: [Band]; let byMonth: [Month] }

  var body: some View {
    List {
      if let stats {
        Section("By price") {
          ForEach(stats.bands) { b in
            LabeledContent(b.label) { Text("\(b.cards.formatted()) · \(usd(b.value)) · \(Int((b.share * 100).rounded()))%").font(.callout.monospacedDigit()) }
          }
        }
        if !stats.byMonth.isEmpty {
          Section("Bought by month") {
            Chart(stats.byMonth.suffix(24)) { m in BarMark(x: .value("Month", m.month), y: .value("Paid", m.paid)) }
              .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(usd(d)) } } } }
              .chartXAxis { AxisMarks { v in AxisValueLabel { if let m = v.as(String.self) { Text(m) } } } }
              .frame(height: 160)
          }
        }
        ForEach(stats.breakdowns) { b in
          Section(b.name) {
            ForEach(b.rows) { r in
              let row = LabeledContent(r.key.isEmpty ? "—" : (b.id == "finish" ? finishName(r.key) : r.key)) {
                Text("\(r.cards.formatted()) · \(usd(r.value))").font(.callout.monospacedDigit())
              }
              if let param = b.param { NavigationLink { CardsList(title: r.key, filter: filterFor(param, r.key)) } label: { row } } else { row }
            }
          }
        }
      } else if let error { Text(error).foregroundStyle(.red) } else { ProgressView() }
    }
    .navigationTitle("Statistics")
    .task(id: model.revision) {
      do { stats = try await model.core.get(model.gamePath("/stats")); error = nil } catch { self.error = error.localizedDescription }
    }
  }

  /// The Cards filter for a breakdown row (only the ones Cards' filter knows).
  private func filterFor(_ param: String, _ key: String) -> CardFilter {
    var f = CardFilter()
    switch param {
    case "rarity": f.rarity = key
    case "finish": f.finish = key
    case "condition": f.condition = key
    case "set": f.set = key
    default: f.extra = [param: key]
    }
    return f
  }
}
