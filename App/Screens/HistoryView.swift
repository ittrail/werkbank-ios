import SwiftUI
import WerkbankKern

/// Der Verlauf. Zieht bei Neuem nach, solange man am Ende ist, und bleibt stehen, wenn man weiter oben liest.
struct HistoryView: View {
  let session: Session
  let visible: Bool
  let h: HistoryModel
  @Environment(Store.self) private var store
  /// Ob man unten mitliest. Das ändert nur, wer selbst rollt: Kommt der Verlauf erst nach dem ersten Zeichnen oder wächst er, will deshalb niemand weiter oben lesen.
  @State private var follow = true
  /// Ob das Ende wirklich zu sehen ist
  @State private var there = true
  /// Jemand rollt: mit dem Finger, mit einem Tipp auf die Uhr oder mit VoiceOver. Was wir selbst sanft rollen, zählt nicht.
  @State private var hand = false
  @State private var ours = false
  /// Oben ist nichts mehr zu lesen: Früheres wird gebraucht
  @State private var top = false
  @State private var trip = 0
  @Environment(\.accessibilityReduceMotion) private var still
  private static let end = "ende"

  var body: some View {
    ScrollViewReader { list in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) { Group {
          if h.older {
            Button { Task { await older(list) } } label: { HStack(spacing: 8) { if h.loading { ProgressView().controlSize(.small) }; Text(t(h.loading ? "session.olderLoading" : "session.older")) }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.gruen).frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect) }
              .buttonStyle(RowStyle())
          }
          ForEach(h.rows) { row in HistoryRow(row: row).equatable().contextMenu { copyMenu(row) } }
          if h.rows.isEmpty { state }
          Color.clear.frame(height: 14).id(Self.end).accessibilityHidden(true)
        }
        // Den Rand trägt jede Zeile selbst. Läge er um den Stapel, hielte die Rollstelle die Zeile auch waagrecht fest und schöbe den Verlauf an den linken Rand.
        .frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 18).frame(maxWidth: .infinity) }
        .padding(.top, 14)
      }
      .defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(follow ? .bottom : .top, for: .sizeChanges).defaultScrollAnchor(.top, for: .alignment)
      .scrollDismissesKeyboard(.interactively)
      .onScrollPhaseChange { _, now in hand = now != .idle && !(now == .animating && ours); if now == .idle { ours = false } }
      .onScrollGeometryChange(for: Reach.self) { Reach($0) } action: { old, new in
        there = new.atEnd
        if new.atEnd { follow = true }
        else if hand { follow = false }
        // Es ist etwas dazugekommen, oder das gelbe Schild, die Tastatur, ein wachsendes Schreibfeld nehmen unten Platz weg. Wer am Ende war, bleibt dort.
        else if follow { if new.content != old.content || new.height != old.height { toEnd(list) } else if old.atEnd { follow = false } }
        top = new.atTop && !h.rows.isEmpty && (!follow || new.content <= new.height)
      }
      // Die Höhen der Zeilen stimmen erst, wenn sie gezeichnet sind, und die letzte Änderung daran meldet SwiftUI manchmal nicht. Darum noch ein paarmal nachrollen, auch wenn das Ende schon da scheint.
      .task(id: trip) { for n in 0..<20 where trip > 0 { try? await Task.sleep(for: .milliseconds(80)); if Task.isCancelled || !follow || hand || there && n > 3 { return }; if !ours { list.scrollTo(Self.end, anchor: .bottom) } } }
      // Erst wenn man oben ankommt oder noch Platz ist. Beim Aufgehen steht der Verlauf einen Augenblick lang am Anfang, und das ist kein Grund, Früheres zu holen.
      .onChange(of: Need(top: top && h.loaded && h.older, first: h.rows.first?.id)) { _, now in if now.top, now.first != nil { Task { await older(list) } } }
      // Wer etwas abschickt, will es dort stehen sehen, und die Antwort danach auch
      .onChange(of: store.sending.contains(session.id)) { _, on in if on { toEnd(list, gently: true) } }
      .overlay(alignment: .bottomTrailing) {
        if !follow, !h.rows.isEmpty {
          Button { toEnd(list, gently: true) } label: { Icon(.down, 18).foregroundStyle(Color.ink).frame(width: 44, height: 44).background(Color.tisch, in: .rect(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.linie2) } }
            .buttonStyle(RowStyle()).padding(12).accessibilityLabel(t("app.toEnd")).transition(.opacity)
        }
      }
    }
    .task(id: "\(session.lastActivity)\(session.state)\(store.rights(session.id).online)") { await h.refresh() }
    .background(Color.tisch)
  }
  private struct Need: Equatable { let top: Bool, first: String? }
  private struct Reach: Equatable {
    let atEnd: Bool, atTop: Bool, height: CGFloat, content: CGFloat
    init(_ g: ScrollGeometry) { height = g.containerSize.height - g.contentInsets.bottom; content = g.contentSize.height; atEnd = g.contentOffset.y + height >= content - 60; atTop = g.contentOffset.y + g.contentInsets.top < 120 }
  }
  private func toEnd(_ list: ScrollViewProxy, gently: Bool = false) {
    follow = true; trip += 1
    if gently, visible, !still, !there { ours = true; withAnimation(.snappy(duration: 0.25)) { list.scrollTo(Self.end, anchor: .bottom) } } else { list.scrollTo(Self.end, anchor: .bottom) }
  }
  /// Die oberste sichtbare Zeile bleibt, wo sie ist, wenn darüber etwas dazukommt
  private func older(_ list: ScrollViewProxy) async {
    let first = h.rows.first?.id
    await h.loadOlder()
    if let first, !follow { list.scrollTo(first, anchor: .top) }
  }
  @ViewBuilder private var state: some View {
    // Ist der PC weg, sagt das schon die Zeile unter dem Verlauf
    if let e = h.error { if store.rights(session.id).online { Note(e).padding(.top, 8) } }
    else if !h.loaded { HStack(spacing: 10) { ProgressView(); Text(t("session.historyLoading")).foregroundStyle(Color.ink2) }.frame(maxWidth: .infinity, minHeight: 120) }
    else { Text(t("session.historyEmpty")).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, minHeight: 120) }
  }
  @ViewBuilder private func copyMenu(_ row: HistoryModel.Row) -> some View {
    if let turn = h.turns[safe: row.turn] {
      if case .piece(let p) = row.kind, case .code(let c, _) = p.kind { Button { copy(c, store) } label: { MenuItem(t("app.copyCode"), .copy) } }
      Button { copy(turn.text, store) } label: { MenuItem(t("app.copyMessage"), .copy) }
      ShareLink(item: turn.text) { MenuItem(t("app.share"), .share) }
    }
  }
}

@MainActor func copy(_ s: String, _ store: Store, secret: Bool = false) {
  // Passwörter verlassen dieses Gerät nicht über die gemeinsame Zwischenablage und verfallen nach zwei Minuten
  UIPasteboard.general.setItems([["public.utf8-plain-text": s]], options: secret ? [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)] : [:])
  store.tell(t("common.copied"))
}

private struct HistoryRow: View, Equatable {
  let row: HistoryModel.Row
  nonisolated static func == (a: Self, b: Self) -> Bool { a.row == b.row }
  var body: some View {
    switch row.kind {
    case .mine(let turn):
      VStack(alignment: .leading, spacing: 5) {
        if turn.at > 0 { Text(Wording.when(turn.at)).font(.footnote).foregroundStyle(Color.ink2) }
        Text(AttributedString(turn.text).whole).font(.body.weight(.medium)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        if turn.images > 0 { Text(t("session.images", ["n": Int(turn.images)])).font(.footnote).foregroundStyle(Color.ink2) }
      }
      .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Color.ink)
      .background(Color.gruenHell, in: UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 9, bottomTrailingRadius: 9, topTrailingRadius: 9)).padding(.vertical, 12)
      .accessibilityElement(children: .combine).accessibilityLabel(t("app.youSaid", ["text": turn.text]))
    case .steps(let n): Text(t("session.steps", ["n": Int(n)])).font(.footnote).foregroundStyle(Color.ink2).padding(.top, 8).padding(.bottom, 4)
    case .piece(let p): PieceView(piece: p)
    }
  }
}

/// Ein Stück gesetzter Text
struct PieceView: View {
  let piece: Piece
  @Environment(Store.self) private var store
  @ScaledMetric(relativeTo: .body) private var step: CGFloat = 22
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      ForEach(0..<piece.quote, id: \.self) { _ in Color.linie2.frame(width: 2).padding(.trailing, 12) }
      if piece.depth > 0 {
        Color.clear.frame(width: CGFloat(min(piece.depth, 4) - 1) * step, height: 1)
        Text(piece.marker ?? "").monospacedDigit().foregroundStyle(Color.ink2).frame(minWidth: step, alignment: .leading).padding(.trailing, piece.marker == nil || piece.marker!.count > 2 ? 4 : 0).accessibilityHidden(piece.marker == "•" || piece.marker == nil)
      }
      content.frame(maxWidth: .infinity, alignment: .leading)
    }
    .foregroundStyle(Color.ink).padding(.vertical, piece.depth > 0 ? 3 : 6)
  }
  @ViewBuilder private var content: some View {
    switch piece.kind {
    case .text(let s): Text(s.styled()).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    case .heading(let n, let s): Text(s.styled(size: n < 3 ? 20 : 17)).font(.engraved(n == 1 ? 23 : n == 2 ? 20 : 17, n < 3 ? .title3 : .headline)).padding(.top, 8).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    case .rule: Color.linie.frame(height: 1).padding(.vertical, 8)
    case .code(let c, _): CodeBlock(code: c)
    case .table(let tb): TableBlock(table: tb)
    }
  }
}
private struct CodeBlock: View {
  let code: String
  @Environment(Store.self) private var store
  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ScrollView(.horizontal) { Text(code).font(.mono(13.5)).lineSpacing(3).textSelection(.enabled).padding(.leading, 13).padding(.vertical, 12).fixedSize(horizontal: true, vertical: true) }.scrollIndicators(.hidden).sideways()
      IconButton(.copy, t("app.copyCode"), size: 16) { copy(code, store) }.foregroundStyle(Color.ink2)
    }
    .background(Color.tisch2, in: .rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.linie) }.clipShape(.rect(cornerRadius: 7))
  }
}
private struct TableBlock: View {
  let table: Piece.Table
  var body: some View {
    let n = max(table.head.count, table.rows.map(\.count).max() ?? 0)
    ScrollView(.horizontal) {
      Columns(count: n, trailing: table.trailing) {
        if !table.head.isEmpty { line(table.head, n, head: true); Color.linie2.frame(height: 1) }
        ForEach(Array(table.rows.enumerated()), id: \.offset) { _, r in line(r, n, head: false); Color.linie.frame(height: 1) }
      }
    }
    .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal).sideways()
  }
  private func line(_ cells: [AttributedString], _ n: Int, head: Bool) -> some View {
    ForEach(0..<n, id: \.self) { i in
      Text((cells[safe: i] ?? AttributedString()).styled(.subheadline, size: 15)).font(head ? .engraved(15, .subheadline) : .subheadline)
        .multilineTextAlignment(table.trailing[safe: i] == true ? .trailing : .leading).padding(.vertical, 9)
    }
  }
}
/// Spalten so breit wie ihr Inhalt, höchstens 280 Punkt, dann bricht er um. `Grid` misst die Zeilenhöhe vor dem Umbruch, und lange Zellen lägen übereinander.
/// Die Teile kommen Zeile für Zeile: erst die Zellen, dann der Strich darunter.
private struct Columns: Layout {
  let count: Int, trailing: [Bool]
  private let gap: CGFloat = 20, most: CGFloat = 280
  struct Sizes { var widths: [CGFloat] = [], heights: [CGFloat] = [], bases: [CGFloat] = [] }
  func makeCache(subviews: Subviews) -> Sizes {
    guard count > 0 else { return Sizes() }
    var z = Sizes(widths: Array(repeating: 0, count: count))
    for (k, v) in subviews.enumerated() where k % (count + 1) < count { z.widths[k % (count + 1)] = max(z.widths[k % (count + 1)], min(most, v.sizeThatFits(.unspecified).width.rounded(.up))) }
    for r in stride(from: 0, to: subviews.count, by: count + 1) {
      let d = (0..<count).map { subviews[r + $0].dimensions(in: .init(width: z.widths[$0], height: nil)) }, base = d.map { $0[.firstTextBaseline] }.max() ?? 0
      z.bases.append(base); z.heights.append(d.map { $0.height + base - $0[.firstTextBaseline] }.max() ?? 0)
    }
    return z
  }
  private func width(_ z: Sizes) -> CGFloat { z.widths.reduce(0, +) + gap * CGFloat(max(0, count - 1)) }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Sizes) -> CGSize { CGSize(width: width(cache), height: cache.heights.reduce(0) { $0 + $1 + 1 }) }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Sizes) {
    var y = b.minY
    for (r, h) in cache.heights.enumerated() {
      var x = b.minX
      for i in 0..<count {
        let v = subviews[r * (count + 1) + i], w = cache.widths[i], own = ProposedViewSize(width: w, height: nil), d = v.dimensions(in: own), right = trailing.indices.contains(i) && trailing[i]
        v.place(at: CGPoint(x: right ? x + w - d.width : x, y: y + cache.bases[r] - d[.firstTextBaseline]), proposal: own)
        x += w + gap
      }
      subviews[r * (count + 1) + count].place(at: CGPoint(x: b.minX, y: y + h), proposal: .init(width: width(cache), height: 1))
      y += h + 1
    }
  }
}
