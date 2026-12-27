import Charts
import SwiftUI
import WerkbankKern

private extension UsageLimit {
  /// Ab hier wird es eng: gelb, wie alles, was den Menschen braucht
  var tight: Bool { used >= 80 }
  /// Abgerundet: 100 % steht erst da, wenn nichts mehr geht
  var percent: Int { Int(used) }
  @MainActor var name: String { t(kind == .fiveHours ? "usage.fiveHour" : "usage.sevenDay") }
}
private extension ClaudeAccount { @MainActor var title: String { name.nonEmpty ?? plan.nonEmpty ?? t("usage.account") } }

// MARK: Zeile auf der Tafel

/// Das Konto, das seinem Limit am nächsten ist
struct LimitLine: View {
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    // Abgelaufenes verschwindet auch, wenn gerade nichts Neues kommt
    TimelineView(.everyMinute) { _ in
      let all = store.accounts()
      if let a = all.first {
        let more = all.count > 1, big = type.isAccessibilitySize
        Button { nav.open(.usage) } label: {
          VStack(spacing: 0) {
            HStack(spacing: 12) {
              Icon(.chart, 18).foregroundStyle(Color.ink2)
              let name = Text(a.title).font(.subheadline.weight(.semibold)).lines(1), over = name.frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
              let bars = ForEach(a.limits, id: \.kind) { l in
                HStack(spacing: 8) { Text(l.name).font(.footnote).foregroundStyle(Color.ink2).fixedSize(); Percent(limit: l, font: .engraved(15, .subheadline)); Meter(limit: l, height: 6).frame(minWidth: 20) }
              }
              // Passt nicht alles nebeneinander, kommt zuerst der Name darüber, dann bekommt jedes Limit seine Zeile, und erst dann fallen die Balken weg
              ViewThatFits(in: .horizontal) {
                if !big {
                  HStack(spacing: 12) { if more { name }; bars }
                  VStack(alignment: .leading, spacing: 4) { if more { over }; HStack(spacing: 12) { bars } }
                }
                VStack(alignment: .leading, spacing: 6) { if more { over }; bars }
                VStack(alignment: .leading, spacing: 6) {
                  if more { over }
                  ForEach(a.limits, id: \.kind) { l in HStack(spacing: 8) { Text(l.name).font(.footnote).foregroundStyle(Color.ink2); Percent(limit: l, font: .engraved(15, .subheadline)) } }
                }
              }
            }
            .padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            Color.linie.frame(height: 1)
          }
          .foregroundStyle(Color.ink).contentShape(.rect)
        }
        .buttonStyle(RowStyle()).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityHint(t("usage.open"))
        .accessibilityLabel(((more ? [a.title] : []) + a.limits.map { t("usage.meter", ["limit": $0.name, "n": $0.percent]) }).joined(separator: ", "))
      }
    }
  }
}
private struct Percent: View {
  let limit: UsageLimit, font: Font
  var body: some View {
    Text(verbatim: "\(limit.percent) %").font(font).monospacedDigit().fixedSize().foregroundStyle(limit.tight ? Color.schildInk : .ink)
      .padding(.horizontal, limit.tight ? 6 : 0).padding(.vertical, limit.tight ? 1 : 0).background(limit.tight ? Color.schild : .clear, in: .rect(cornerRadius: 5))
  }
}
private struct Meter: View {
  let limit: UsageLimit
  var height: CGFloat = 9
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.tisch3)
        if limit.used > 0 { Capsule().fill(limit.tight ? Color.schildTief : .eigen).overlay { if limit.tight { Capsule().fill(Color.schild).padding(1) } }.frame(width: max(height, g.size.width * min(1, limit.used / 100))) }
      }
    }
    .frame(height: height).accessibilityHidden(true)
  }
}

// MARK: Seite

/// Limits der Claude-Konten und Tokens über alle PCs, nach Zeit, Projekt, Sitzung und Modell
struct UsageScreen: View {
  private struct Shown { let usage: Usage, edges: [Int64], step: Step }
  private struct Query: Hashable { let pc: String?, edges: [Int64], online: [String] }
  private enum By: String, CaseIterable { case projects = "usage.projects", sessions = "usage.sessions", models = "usage.models", time = "usage.bars" }
  /// Schmaler als etwa fünf Punkte trifft kein Finger einen Balken
  private static let bars = 60

  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @SceneStorage("verbrauch.zeitraum") private var period = Period.days7
  @SceneStorage("verbrauch.nach") private var by = By.projects
  @State private var wish: Step?
  @State private var from: Date?
  @State private var to = Date.now
  @State private var pick: String?
  @State private var since: Int64 = 0
  @State private var now = Date.now
  @State private var shown: Shown?
  @State private var failed = false

  var body: some View {
    let peers = store.peers.filter { $0.status != .removed && $0.granted?.projects != .nothing }, pc = pick.flatMap { p in peers.contains { $0.id == p } ? p : nil }
    let range = period.range(now: now, since: since, free: from.map { ($0, to) })
    let can = Step.allCases.compactMap { s in s.edges(range.from, range.to, most: Self.bars + 1).flatMap { $0.count > 2 ? (step: s, edges: $0) : nil } }
    // Von selbst die feinste Einteilung, bei der noch Luft zwischen den Balken bleibt
    let use = can.first { $0.step == wish } ?? can.first { $0.edges.count <= 32 } ?? can.last ?? (step: .hour, edges: [range.from, range.to])
    Page(t("usage.title")) {} content: {
      if peers.isEmpty { Blank(title: t("app.noPeers"), text: t("usage.noPc")) { Button { nav.sheet = .pair } label: { IconLabel(t("app.connect"), .scan) }.buttonStyle(.plate(.main)) }.frame(maxHeight: .infinity, alignment: .top) }
      else {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            limits
            SectionTitle(t("usage.tokens")).padding(.top, 12)
            Chips(label: t("usage.period"), options: Period.allCases.map { ($0, t($0.rawValue)) }, value: Binding { period } set: { if $0 == .free, from == nil { from = Date(ms: range.from); to = Date(ms: range.to - 1) }; period = $0 })
            if period == .free { free }
            if peers.count > 1 { Chips(label: "PC", options: [(String?.none, t("usage.allPcs"))] + peers.map { (Optional($0.id), $0.name) }, value: Binding { pc } set: { pick = $0 }) }
            if can.count > 1 {
              VStack(alignment: .leading, spacing: 6) {
                Text(t("usage.step")).font(.footnote).foregroundStyle(Color.ink2).accessibilityHidden(true)
                Segments(label: t("usage.step"), options: can.map { ($0.step, t($0.step.rawValue)) }, value: Binding { use.step } set: { wish = $0 }).frame(maxWidth: 420)
              }
            }
            if let x = shown { tokens(x, fresh: x.edges == use.edges) } else { Text(t(failed ? "remote.errFailed" : "usage.loading")).foregroundStyle(Color.ink2).padding(.vertical, 12) }
            Text((since > 0 ? t("usage.since", ["when": Wording.day(since, year: true)]) + " " : "") + t("usage.noConvert")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: 760, alignment: .leading).padding(16).frame(maxWidth: .infinity, alignment: nav.wide ? .leading : .center)
        }
      }
    }
    .task(id: Query(pc: pc, edges: use.edges, online: peers.filter { $0.status == .connected }.map(\.id))) {
      guard !peers.isEmpty else { return }
      // Nur solange jemand hinsieht: oft, bis alles gelesen ist, dann jede Minute
      while !Task.isCancelled {
        let u = try? await store.client.usage(peer: pc, edges: use.edges)
        guard !Task.isCancelled else { return }
        failed = u == nil
        if let u { shown = Shown(usage: u, edges: use.edges, step: use.step); if u.since > 0, u.since != since { since = u.since } }
        try? await Task.sleep(for: .seconds(u.map { $0.ready < 1 } ?? false ? 3 : 60))
        if !Task.isCancelled { now = .now }
      }
    }
  }

  private var limits: some View {
    TimelineView(.everyMinute) { _ in
      let all = store.accounts()
      VStack(alignment: .leading, spacing: 12) {
        SectionTitle(t("usage.limits"))
        if all.isEmpty { Text(t("usage.limitsNone")).font(.subheadline).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }
        ForEach(all, id: \.id) { AccountPlate(account: $0) }
      }
    }
  }
  private var free: some View {
    let first = Binding { from ?? .now } set: { from = $0 }
    return VStack(alignment: .leading, spacing: 6) { DatePicker(t("usage.from"), selection: first, in: ...Date.now, displayedComponents: .date); DatePicker(t("usage.to"), selection: $to, in: ...Date.now, displayedComponents: .date) }
      .tint(.gruen).environment(\.locale, Texts.current.locale).frame(maxWidth: 360)
  }

  @ViewBuilder private func tokens(_ x: Shown, fresh: Bool) -> some View {
    let u = x.usage, some = u.sum.output + u.sum.input + u.sum.cacheRead + u.sum.cacheWrite > 0, notes = (u.ready < 1 ? [t("usage.reading", ["n": Int(u.ready * 100)])] : []) + u.notes.map { sentence($0) }
    if !notes.isEmpty { Note(notes.joined(separator: "\n")) }
    if some {
      let views = u.bars.count > 1 ? By.allCases : [.projects, .sessions, .models], by = views.contains(by) ? by : .projects, rows = rows(x, by), most = max(1, rows.map(\.sum.output).max() ?? 1)
      Figures(sum: u.sum)
      if u.bars.count > 1 { UsageChart(bars: u.bars, edges: x.edges, step: x.step).id(x.edges) }
      Segments(label: t("usage.split"), options: views.map { ($0, t($0.rawValue)) }, value: Binding { by } set: { self.by = $0 }).padding(.top, 6)
      LazyVStack(spacing: 0) { ForEach(rows) { ShareRow(row: $0, most: most) } }
      if by == .sessions { Text(t("usage.sessionsNote")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }
    } else if fresh, u.ready >= 1 { Text(t("usage.nothing")).foregroundStyle(Color.ink2).padding(.vertical, 12) }
  }
  private func rows(_ x: Shown, _ by: By) -> [ShareRow.Row] {
    let u = x.usage
    switch by {
    case .projects: return u.projects.map { .init(id: $0.id, name: $0.name.nonEmpty ?? t("usage.noProject"), sum: $0.sum, project: $0.id, route: $0.id.isEmpty ? nil : .project($0.id, .agents)) }
    case .sessions: return u.sessions.map { .init(id: $0.id, name: $0.name, sum: $0.sum, project: $0.projectId, route: .session($0.id)) }
    case .models: return u.models.map { .init(id: $0.id, name: $0.name, sum: $0.sum) }
    case .time: return u.bars.indices.reversed().filter { u.bars[$0].output > 0 }.map { .init(id: "\(x.edges[$0])", name: Wording.section(x.edges[$0], x.edges[$0 + 1], x.step), sum: u.bars[$0]) }
    }
  }
}

/// Ein Claude-Konto: wie viel verbraucht ist und wann es neu beginnt
private struct AccountPlate: View {
  let account: ClaudeAccount
  var body: some View {
    let a = account, at = a.limits.map(\.at).max() ?? 0, fresh = Date.now.ms - at < 90_000
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline, spacing: 8) { Text(a.title).font(.engraved(19, .title3)); if !a.plan.isEmpty, a.plan != a.title { Text(a.plan).font(.subheadline).foregroundStyle(Color.ink2) } }.accessibilityElement(children: .combine)
      ForEach(a.limits, id: \.kind) { l in
        VStack(alignment: .leading, spacing: 5) {
          HStack { Text(l.name); Spacer(); Percent(limit: l, font: .engraved(19, .title3)) }
          Meter(limit: l)
          Text(t("usage.resetsLong", ["when": Wording.near(l.resets)])).font(.footnote).foregroundStyle(Color.ink2)
        }
        .accessibilityElement(children: .combine)
      }
      Text(((a.pcs.isEmpty ? [] : [t("usage.usedOn", ["list": a.pcs.joined(separator: ", ")])]) + [t("usage.asOf", ["when": fresh ? t("time.now") : Wording.near(at)])]).joined(separator: "\n")).font(.footnote).foregroundStyle(Color.ink2)
    }
    .fixedSize(horizontal: false, vertical: true).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.tisch2, in: .rect(cornerRadius: 8))
  }
}

/// Eine von vielen Möglichkeiten in einer Zeile, die sich schieben lässt. Bei großer Schrift bricht sie um.
private struct Chips<V: Hashable>: View {
  let label: String, options: [(V, String)]
  @Binding var value: V
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    Group {
      if type.isAccessibilitySize { FlowRow(spacing: 8) { all } }
      else { ScrollView(.horizontal) { HStack(spacing: 7) { all }.padding(.horizontal, 16) }.scrollIndicators(.hidden).sideways().padding(.horizontal, -16) }
    }
    .accessibilityElement(children: .contain).accessibilityLabel(label)
  }
  private var all: some View {
    ForEach(options, id: \.0) { o in
      let on = o.0 == value
      Button { value = o.0 } label: {
        Text(o.1).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(on ? Color.aufGruen : .ink).padding(.horizontal, 14).frame(minHeight: 44)
          .background(on ? Color.gruen : .tisch3, in: .rect(cornerRadius: 7)).contentShape(.rect)
      }
      .buttonStyle(.plain).hoverEffect(.highlight).accessibilityAddTraits(on ? .isSelected : [])
    }
  }
}

private struct Figures: View {
  let sum: Tokens
  var body: some View {
    FlowRow(spacing: 14) {
      one("usage.out", sum.output, big: true)
      one("usage.agents", sum.agents, more: sum.output > 0 ? t("usage.agentsShare", ["n": Int((Double(sum.agents) * 100 / Double(sum.output)).rounded())]) : nil)
      one("usage.input", sum.input); one("usage.read", sum.cacheRead); one("usage.write", sum.cacheWrite)
    }
  }
  private func one(_ key: String, _ n: Int64, big: Bool = false, more: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(t(key)).font(.footnote).foregroundStyle(Color.ink2); Text(Wording.count(n)).font(big ? .engraved(30, .largeTitle) : .engraved(19, .title3)).monospacedDigit()
      if let more { Text(more).font(.footnote).foregroundStyle(Color.ink2) }
    }
    .padding(.trailing, 12).accessibilityElement(children: .combine)
  }
}

/// Ausgabe je Abschnitt, unten die Sitzungen selbst, darauf ihre Agents. Tippen oder Ziehen nennt einen Balken; VoiceOver liest sie einzeln vor.
private struct UsageChart: View {
  let bars: [Tokens], edges: [Int64], step: Step
  @State private var pick: Int?
  @State private var width: CGFloat = 320
  var body: some View {
    let lines = ticks(bars.map(\.output).max() ?? 0), n = bars.count, top = lines.last!, thin = MarkDimension.fixed(min(26, max(1, width / CGFloat(n) - 2)))
    VStack(alignment: .leading, spacing: 8) {
      // Der gewählte Balken steht hier statt daneben: Unter dem Finger läse ihn niemand
      Group {
        if let i = pick, bars.indices.contains(i) { Text(said(i)).font(.subheadline) }
        else { FlowRow(spacing: 16) { key(.eigen, "usage.own"); key(.agents, "usage.byAgents") } }
      }
      .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).accessibilityHidden(true)
      Chart {
        if let i = pick { RectangleMark(xStart: .value("", Double(i) - 0.5), xEnd: .value("", Double(i) + 0.5), yStart: .value("", 0), yEnd: .value("", top)).foregroundStyle(Color.ink.opacity(0.09)).accessibilityHidden(true) }
        ForEach(bars.indices, id: \.self) { i in
          let b = bars[i], mine = b.output - b.agents, x = PlottableValue.value("", Double(i))
          if mine > 0 { BarMark(x: x, yStart: .value("", 0), yEnd: .value("", mine), width: thin).foregroundStyle(Color.eigen).cornerRadius(b.agents > 0 ? 0 : 3).accessibilityLabel(Wording.section(edges[i], edges[i + 1], step)).accessibilityValue(said(i)) }
          if b.agents > 0 {
            BarMark(x: x, yStart: .value("", mine), yEnd: .value("", b.output), width: thin).foregroundStyle(Color.agents).cornerRadius(3).accessibilityLabel(Wording.section(edges[i], edges[i + 1], step)).accessibilityValue(said(i)).accessibilityHidden(mine > 0)
            if mine > 0 { RectangleMark(x: x, y: .value("", mine), width: thin, height: 2).foregroundStyle(Color.tisch).accessibilityHidden(true) }
          }
        }
      }
      .chartXScale(domain: -0.5...Double(n) - 0.5).chartYScale(domain: 0...top).chartLegend(.hidden)
      .chartYAxis { AxisMarks(position: .leading, values: lines) { v in AxisGridLine().foregroundStyle(v.index == 0 ? Color.linie2 : .linie); AxisValueLabel { if let n = v.as(Int64.self), n > 0 { Text(Wording.count(n)).font(.caption).foregroundStyle(Color.ink2) } } } }
      .chartXAxis { AxisMarks(values: marks(n)) { v in AxisValueLabel(anchor: .top) { if let i = v.as(Double.self) { Text(Wording.mark(edges[Int(i)], step, bars: n)).font(.caption).foregroundStyle(Color.ink2).fixedSize() } } } }
      .chartOverlay { p in
        GeometryReader { g in
          let at: (CGPoint) -> Int? = { q in p.plotFrame.flatMap { p.value(atX: q.x - g[$0].minX, as: Double.self) }.map { min(n - 1, max(0, Int($0.rounded()))) } }
          Color.clear.contentShape(.rect).accessibilityHidden(true)
            .onTapGesture { q in let i = at(q); pick = pick == i ? nil : i }
            // Senkrecht gehört der Finger der Seite, waagrecht den Balken
            .gesture(Sideways { pick = at($0) })
        }
      }
      .frame(height: 210).onGeometryChange(for: CGFloat.self) { $0.size.width - 56 } action: { width = $0 }
      .accessibilityElement(children: .contain).accessibilityLabel(t("usage.chart"))
    }
  }
  /// So viele Marken, wie ohne Gedränge Platz haben, gerechnet vom Ende
  private func marks(_ n: Int) -> [Double] { let every = max(1, Int(ceil(52 * Double(n) / Double(max(1, width))))); return (0..<n).filter { (n - 1 - $0) % every == 0 }.map(Double.init) }
  private func said(_ i: Int) -> String { t("usage.barSaid", ["when": Wording.section(edges[i], edges[i + 1], step), "n": Wording.count(bars[i].output), "agents": Wording.count(bars[i].agents)]) }
  private func key(_ c: Color, _ name: String) -> some View { HStack(spacing: 7) { RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 12, height: 12); Text(t(name)).font(.footnote).foregroundStyle(Color.ink2) } }
}

/// Eine Zeile der Aufteilung: Name, Ausgabe, Balken und der Rest klein darunter
private struct ShareRow: View {
  struct Row: Identifiable { let id: String, name: String, sum: Tokens; var project: String?, route: Route? }
  let row: Row, most: Int64
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let p = row.project.flatMap(store.project)
    if let r = row.route, p != nil { Button { nav.open(r) } label: { content(p) }.buttonStyle(RowStyle()).accessibilityElement(children: .combine) } else { content(nil).accessibilityElement(children: .combine) }
  }
  private func content(_ p: Project?) -> some View {
    let s = row.sum
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 10) {
        if let p { ProjectMark(project: p, size: 26).accessibilityHidden(true) }
        Text(row.name).font(.body.weight(.semibold)).multilineTextAlignment(.leading).lines(2).frame(maxWidth: .infinity, alignment: .leading)
        Text(Wording.count(s.output)).font(.engraved(16, .body)).monospacedDigit().fixedSize()
      }
      GeometryReader { g in if s.output > 0 { Capsule().fill(Color.eigen).frame(width: max(5, g.size.width * CGFloat(s.output) / CGFloat(most))) } }.frame(height: 5).accessibilityHidden(true)
      Text(t("usage.sub", ["agents": Wording.count(s.agents), "input": Wording.count(s.input), "read": Wording.count(s.cacheRead), "write": Wording.count(s.cacheWrite)])).font(.footnote).foregroundStyle(Color.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
    .padding(.vertical, 10).foregroundStyle(Color.ink).overlay(alignment: .bottom) { Color.linie.frame(height: 1) }.contentShape(.rect)
  }
}

// MARK: In Worten

extension Wording {
  /// 157.667, 1,28 Mrd.: bis zu einer Million ganz, darüber drei Stellen
  static func count(_ n: Int64) -> String {
    let l = Texts.current.locale
    return abs(n) < 1_000_000 ? n.formatted(.number.locale(l)) : n.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)).locale(l))
  }
  private static var style: Date.FormatStyle { Date.FormatStyle().locale(Texts.current.locale) }
  /// Zeitpunkt in der Nähe: heute und bis morgen früh die Uhrzeit, sonst mit Wochentag
  static func near(_ ms: Int64, now: Date = .now) -> String {
    let d = Date(ms: ms)
    return d.formatted(abs(d.timeIntervalSince(now)) < 18 * 3600 ? style.hour().minute() : style.weekday(.abbreviated).hour().minute())
  }
  static func day(_ ms: Int64, year: Bool = false) -> String { Date(ms: ms).formatted(year ? style.day().month(.abbreviated).year() : style.day().month(.abbreviated)) }
  /// Ein ganzer Abschnitt in Worten
  static func section(_ from: Int64, _ to: Int64, _ step: Step) -> String {
    let a = Date(ms: from)
    switch step {
    case .hour: return "\(a.formatted(style.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))–\(Date(ms: to).formatted(style.hour().minute()))"
    case .day: return a.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
    case .month where Calendar.current.component(.day, from: a) == 1: return a.formatted(style.month(.wide).year())
    default: return "\(day(from)) – \(day(to - 1))"
    }
  }
  /// Marke unter einem Balken
  static func mark(_ ms: Int64, _ step: Step, bars: Int) -> String {
    let d = Date(ms: ms)
    switch step { case .hour: return d.formatted(style.hour()); case .month: return d.formatted(style.month(.abbreviated)); case .day where bars <= 7: return d.formatted(style.weekday(.abbreviated)); default: return day(ms) }
  }
}

/// Ein Finger, der waagrecht zieht. Mit einer DragGesture, auch einer nebenher, rollte die Seite nicht mehr, wenn der Wisch auf dem Diagramm beginnt.
private struct Sideways: UIGestureRecognizerRepresentable {
  let moved: (CGPoint) -> Void
  final class Judge: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { guard let v = (g as? UIPanGestureRecognizer)?.velocity(in: g.view) else { return false }; return abs(v.x) > abs(v.y) }
  }
  func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer { let g = UIPanGestureRecognizer(); g.maximumNumberOfTouches = 1; g.delegate = context.coordinator; return g }
  func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) { if g.state == .began || g.state == .changed { moved(context.converter.localLocation) } }
}
