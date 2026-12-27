// Home: what the collection holds, what it cost and is worth, its value over time, its
// sets and its most valuable cards.

import Charts
import SwiftUI

struct HomeView: View {
  @Environment(AppModel.self) private var model
  @State private var home: Home?
  @State private var folder: DataFolder?
  @State private var timeframe = Timeframe()
  /// The range has been set from Settings (once; then it's the user's choice here).
  @State private var rangeSet = false
  @State private var loadingHistory = false
  @State private var error: String?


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
          if let chart = home.chart, home.cards > 0 {
            ChartSection(chart: chart, timeframe: $timeframe)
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
              ForEach(top) { c in NavigationLink { CardView(key: c.key) } label: { CardLine(card: c) } }
            }
          }
          Section { NavigationLink { StatsView() } label: { Label("Statistics", systemImage: "chart.bar") } }
        } else if let error {
          Text(error).foregroundStyle(.red)
        }
      }
      .navigationTitle(model.gameName)
      .toolbar {
        if model.games.count > 1 {
          ToolbarItem(placement: .topBarTrailing) {
            Menu {
              Picker("Game", selection: Binding(get: { model.game }, set: { id in Task { await model.show(game: id) } })) {
                ForEach(model.games) { g in Text(g.name).tag(g.id) }
              }
            } label: { Label("Game", systemImage: "square.stack.3d.up") }
          }
        }
      }
      .addButton()
      .refreshable { await load() }
      .onAppear { if !rangeSet { timeframe.range = model.settings.chart_range; rangeSet = true } }
      .task(id: "\(model.revision)|\(timeframe.query)") { await load() }
    }
  }

  private func load() async {
    do {
      home = try await model.core.get(model.gamePath("/home?\(timeframe.query)"))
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

/// A value chart's timeframe: a range (30D, 90D, 1Y, All) or Custom, between two days.
struct Timeframe: Equatable {
  static let ranges = ["30D", "90D", "1Y", "All", "Custom"]
  var range = "90D"
  var from = Calendar.current.date(byAdding: .month, value: -6, to: Date()) ?? Date()
  var to = Date()
  /// The chart's query parameters.
  var query: String { range == "Custom" ? "from=\(localDate(from))&to=\(localDate(to))" : "range=\(range)" }
}

/// "Value over time": the timeframe's choices and the chart (touch and drag along it for
/// the values on a day).
struct ChartSection: View {
  let chart: Home.Chart
  @Binding var timeframe: Timeframe

  var body: some View {
    Section {
      Picker("Range", selection: $timeframe.range) { ForEach(Timeframe.ranges, id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
      if timeframe.range == "Custom" {
        DatePicker("From", selection: $timeframe.from, in: ...timeframe.to, displayedComponents: .date)
        DatePicker("To", selection: $timeframe.to, in: timeframe.from...Date(), displayedComponents: .date)
      }
      if chart.marketValue.count + chart.pricePaid.count + chart.estimate.count > 1 {
        ValueChart(chart: chart).frame(height: 220)
      } else {
        Text("No values in this timeframe.").foregroundStyle(.secondary)
      }
    } header: { Text("Value over time") } footer: {
      Text("Touch and drag along the chart for a day's values." + (chart.estimate.isEmpty ? "" : " Dashed: an estimate from today's prices, before price history starts."))
    }
  }
}

/// A card in a list of cards: its picture, name, set and number, and its price.
struct CardLine: View {
  let card: CatalogCard

  var body: some View {
    HStack(spacing: 12) {
      Thumb(uri: card.image_uri)
      VStack(alignment: .leading) { Text(card.name).lineLimit(1); Text("\(card.set.uppercased()) \(card.collector_number)").font(.caption).foregroundStyle(.secondary) }
      Spacer()
      if case .number(let v)? = card.raw["each"], v > 0 { Text(usd(v)).font(.callout.monospacedDigit()) }
    }
  }
}

/// Market value and price paid over time. Touching the chart marks a day and shows its
/// values, which stay after the finger lifts (until the next touch).
struct ValueChart: View {
  let chart: Home.Chart
  /// The day under the finger, while touching.
  @State private var selected: Date?
  /// The day marked: the last one touched.
  @State private var marked: Date?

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
      if let marked {
        RuleMark(x: .value("Date", marked))
          .foregroundStyle(.secondary)
          .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { readout(marked) }
      }
    }
    .chartXSelection(value: $selected)
    .onChange(of: selected) { _, day in if let day { marked = day } }
    .onChange(of: chart.from) { marked = nil } // another timeframe
    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.month(.abbreviated).day()) } }
    .chartXScale(domain: span ?? defaultSpan)
    .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(usd(d)) } } } }
  }

  /// A custom timeframe's days, so the chart spans what was chosen.
  private var span: ClosedRange<Date>? {
    guard chart.range == "Custom", let from = chart.from.flatMap(parseDate), let to = chart.to.flatMap(parseDate), from <= to else { return nil }
    return from...to
  }

  /// The days with values (the usual span).
  private var defaultSpan: ClosedRange<Date> {
    let days = (chart.marketValue + chart.pricePaid + chart.estimate).compactMap { parseDate($0.date) }
    guard let lo = days.min(), let hi = days.max() else { return Date()...Date() }
    return lo...hi
  }

  /// A day's values: market value (or the estimate), and price paid.
  private func readout(_ day: Date) -> some View {
    let worth = value(chart.marketValue, at: day) ?? value(chart.estimate, at: day)
    let paid = value(chart.pricePaid, at: day)
    return VStack(alignment: .leading, spacing: 2) {
      Text(day.formatted(date: .abbreviated, time: .omitted)).font(.caption.weight(.semibold))
      if let worth { Text("Worth \(usd(worth))").font(.caption).foregroundStyle(.blue) }
      if let paid { Text("Paid \(usd(paid))").font(.caption).foregroundStyle(.secondary) }
    }
    .padding(6)
    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
  }

  /// A series' value on a day: its last point on or before it.
  private func value(_ points: [Home.Point], at day: Date) -> Double? {
    let key = localDate(day)
    return points.last { $0.date <= key }?.value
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
  @State private var timeframe = Timeframe()

  struct Page: Decodable {
    let collected: Int; let size: Int; let completion: Double; let cards: Int; let marketValue: Double; let top: [CatalogCard]
    let chart: Home.Chart?
  }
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
        if let chart = page.chart { ChartSection(chart: chart, timeframe: $timeframe) }
        if !page.top.isEmpty {
          Section("Most valuable") { ForEach(page.top) { c in NavigationLink { CardView(key: c.key) } label: { CardLine(card: c) } } }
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
    .onAppear { if page == nil { timeframe.range = model.settings.chart_range } }
    .task(id: "\(model.revision)|\(timeframe.query)") {
      do { page = try await model.core.get(model.gamePath("/set?code=\(q(code))&\(timeframe.query)")); error = nil } catch { self.error = error.localizedDescription }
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
  struct Band: Decodable, Identifiable { let label: String; let cards: Int; let value: Double; let share: Double; let min: Double?; let max: Double?; var id: String { label } }
  struct Month: Decodable, Identifiable { let month: String; let cards: Int; let paid: Double; var id: String { month } }
  struct Stats: Decodable { let breakdowns: [Breakdown]; let bands: [Band]; let byMonth: [Month]; let mostCopies: [CatalogCard]? }
  /// The month bar under the finger, and the month picked (the last one touched), to
  /// open its cards.
  @State private var month: String?
  @State private var picked: String?
  @State private var openMonth: String?

  var body: some View {
    List {
      if let stats {
        Section("By price") {
          ForEach(stats.bands) { b in
            NavigationLink { CardsList(title: b.label, filter: bandFilter(b)) } label: {
              LabeledContent(b.label) { Text("\(b.cards.formatted()) · \(usd(b.value)) · \(Int((b.share * 100).rounded()))%").font(.callout.monospacedDigit()) }
            }
            .disabled(b.cards == 0)
          }
        }
        if let most = stats.mostCopies, !most.isEmpty {
          Section("Most copies") {
            ForEach(most) { c in
              NavigationLink { CardView(key: c.key) } label: {
                HStack { CardLine(card: c); if case .number(let n)? = c.raw["copy_count"] { Text("×\(Int(n))").font(.callout.monospacedDigit()).foregroundStyle(.secondary) } }
              }
            }
          }
        }
        if !stats.byMonth.isEmpty {
          Section {
            Chart(stats.byMonth.suffix(24)) { m in
              BarMark(x: .value("Month", m.month), y: .value("Paid", m.paid)).opacity(picked == nil || picked == m.month ? 1 : 0.4)
            }
              .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(usd(d)) } } } }
              .chartXAxis { AxisMarks { v in AxisValueLabel { if let m = v.as(String.self) { Text(m) } } } }
              .chartXSelection(value: $month)
              .onChange(of: month) { _, m in if let m { picked = m } }
              .frame(height: 160)
            if let m = picked, let row = stats.byMonth.first(where: { $0.month == m }) {
              Button("\(m): \(plural(row.cards, "copy", "copies")), \(usd(row.paid)) paid. Show them") { openMonth = m }
            }
          } header: { Text("Bought by month") } footer: { Text("Touch a month for its cards.") }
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
    .navigationDestination(item: $openMonth) { m in CardsList(title: m, filter: monthFilter(m)) }
    .task(id: model.revision) {
      do { stats = try await model.core.get(model.gamePath("/stats")); error = nil } catch { self.error = error.localizedDescription }
    }
  }

  /// The cards whose one-copy price is in a band.
  private func bandFilter(_ b: Band) -> CardFilter {
    var f = CardFilter()
    if let min = b.min { f.priceMin = String(min) }
    if let max = b.max { f.priceMax = String(format: "%.2f", max - 0.01) } // the band ends below its max
    return f
  }

  /// The copies acquired in a month ("2024-03").
  private func monthFilter(_ m: String) -> CardFilter {
    var f = CardFilter()
    f.extra["acquired_from"] = "\(m)-01"
    if let first = parseDate("\(m)-01"), let next = Calendar.current.date(byAdding: .month, value: 1, to: first),
       let last = Calendar.current.date(byAdding: .day, value: -1, to: next) {
      f.extra["acquired_to"] = localDate(last)
    }
    return f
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
