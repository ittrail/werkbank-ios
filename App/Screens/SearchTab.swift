import SwiftUI
import WerkbankKern

/// Tasten aus dem Suchfeld: Pfeile wählen, die Eingabetaste öffnet
@MainActor @Observable final class SearchKeys { fileprivate(set) var at = 0; fileprivate(set) var go = 0; func open() { go += 1 }; func move(_ by: Int) { at = max(0, at + by) } }

/// Suchen und Springen: Titel sofort, darunter Treffer in allem, was man je geschrieben hat, und zuletzt die in Claudes Antworten
struct SearchModelView: View {
  /// Eine Zeile, die sich wählen lässt
  enum Pick: Identifiable {
    case project(Project), session(Session), written(SearchHit, Session), all(Int), answer(AnswerHit, Session)
    var id: String { switch self { case .project(let p): "p" + p.id; case .session(let s): "s" + s.id; case .written(let h, _): "w\(h.at)\(h.sessionId)\(h.text)"; case .all: "alle"; case .answer(let h, _): "a\(h.at)\(h.before)\(h.sessionId)" } }
  }
  struct Picks { var places: [Pick] = [], written: [Pick] = [], all: [Pick] = [], answers: [Pick] = []; var list: [Pick] { places + written + all + answers } }

  @Binding var query: String
  let keys: SearchKeys
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @State private var found = Found(projects: [], sessions: [])
  @State private var hits: [SearchHit] = []
  /// Bis die Antworten auf das neu Getippte da sind, bleiben die alten stehen, sonst spränge die Liste bei jedem Buchstaben. Darum gehört ihre Frage dazu.
  @State private var answers: (query: String, hits: [AnswerHit]) = ("", [])
  @State private var searching = false
  @State private var every = false
  /// Fürs Sprungfeld am Tablet: schließt es nach der Wahl
  var chosen: () -> Void = {}

  /// Gibt es auch Antworten, stehen darüber nur so viele andere Treffer, sonst sähe man sie nicht. Zwei Plätze davon gehören dem, was man selbst geschrieben hat. nil = es haben alle Platz
  nonisolated static let few = 6
  nonisolated static func above(places: Int, written: Int, answers: Int) -> (places: Int, written: Int)? {
    guard answers > 0, places + written > few + 1 else { return nil }
    let w = min(written, max(2, few - places)); return (min(places, few - w), w)
  }

  var body: some View {
    let q = query.trimmingCharacters(in: .whitespaces), x = picks(q), at = nav.wide && !q.isEmpty ? x.list[safe: min(keys.at, x.list.count - 1)]?.id : nil
    ScrollViewReader { list in
      TableList {
        if q.isEmpty { recent } else {
          if !x.answers.isEmpty, !x.places.isEmpty { SectionTitle(t("palette.places")).plain(top: 14, bottom: 4) }
          ForEach(x.places) { row($0, q, at) }
          if !x.written.isEmpty { SectionTitle(t("app.written")).plain(top: 18, bottom: 4); ForEach(x.written) { row($0, q, at) } }
          ForEach(x.all) { row($0, q, at) }
          if !x.answers.isEmpty { SectionTitle(t("palette.answers")).plain(top: 18, bottom: 4); ForEach(x.answers) { row($0, answers.query, at) } }
          if searching { ProgressView().frame(maxWidth: .infinity).plain(top: 14) }
          else if x.list.isEmpty { Text(t("palette.none")).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).plain(top: 16) }
          if let p = store.peers.first(where: { $0.indexing < 1 && $0.status == .connected }) { Text(t("app.indexing", ["name": p.name, "percent": Int(p.indexing * 100)])).font(.footnote).foregroundStyle(Color.ink2).plain(top: 14) }
        }
      }
      .scrollDismissesKeyboard(.immediately)
      .onChange(of: keys.at) { if let id = x.list[safe: min(keys.at, x.list.count - 1)]?.id { list.scrollTo(id) } }
    }
    .onChange(of: keys.go) { if q.isEmpty { if let r = known.first { go(r) } } else if let p = x.list[safe: min(keys.at, x.list.count - 1)] { go(p) } }
    .task(id: q) {
      keys.at = 0; every = false
      guard !q.isEmpty else { found = Found(projects: [], sessions: []); hits = []; answers = ("", []); searching = false; return }
      let c = store.client
      let f = await Task.detached(priority: .userInitiated) { c.jump(query: q, limit: 30) }.value
      guard !Task.isCancelled else { return }
      found = f
      guard q.count > 1 else { hits = []; answers = ("", []); searching = false; return }
      searching = true
      // Beides fragt die PCs: erst, wenn die Finger ruhen. In den Antworten zu suchen dauert länger, darum wartet das andere nicht darauf.
      try? await Task.sleep(for: .milliseconds(120))
      guard !Task.isCancelled else { return }
      async let said = try? c.searchAnswers(query: q)
      let h = (try? await c.search(query: q)) ?? []
      guard !Task.isCancelled else { return }
      hits = h
      let a = await said ?? []
      guard !Task.isCancelled else { return }
      answers = (q, a); searching = false
    }
  }
  private func picks(_ q: String) -> Picks {
    guard !q.isEmpty else { return Picks() }
    var x = Picks(places: found.projects.map(Pick.project) + found.sessions.map(Pick.session), written: hits.compactMap { h in store.session(h.sessionId).map { .written(h, $0) } }, answers: answers.hits.compactMap { h in store.session(h.sessionId).map { .answer(h, $0) } })
    if !every, let n = Self.above(places: x.places.count, written: x.written.count, answers: x.answers.count) {
      x.all = [.all(x.places.count + x.written.count)]; x.places = Array(x.places.prefix(n.places)); x.written = Array(x.written.prefix(n.written))
    }
    return x
  }
  private func row(_ p: Pick, _ q: String, _ at: String?) -> some View {
    Button { go(p) } label: {
      switch p {
      case .project(let p): ProjectLine(project: p)
      case .session(let s): SessionRow(session: s).padding(.vertical, 8)
      case .written(let h, let s): HitRow(session: s, text: h.text, at: h.at, query: q, chosen: at == p.id)
      case .all(let n): Text(t("palette.showAll", ["n": n])).font(.subheadline.weight(.semibold)).foregroundStyle(Color.gruen).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(.rect)
      case .answer(let h, let s): HitRow(session: s, text: h.text, at: h.at, query: q, chosen: at == p.id)
      }
    }
    .buttonStyle(RowStyle()).background { if at == p.id { RoundedRectangle(cornerRadius: 7).fill(Color.gruenHell).padding(.horizontal, -8) } }.plain()
  }
  private var known: [Route] { store.recent.compactMap { store.session($0) != nil ? .session($0) : store.project($0) != nil ? .project($0, .agents) : nil } }
  @ViewBuilder private var recent: some View {
    if known.isEmpty { Text(t("app.searchHint")).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).plain(top: 16) }
    else {
      SectionTitle(t("app.lastOpened")).plain(top: 16, bottom: 4)
      ForEach(known, id: \.self) { r in
        Button { go(r) } label: { if case .session(let id) = r, let s = store.session(id) { SessionRow(session: s).padding(.vertical, 8) } else if case .project(let id, _) = r, let p = store.project(id) { ProjectLine(project: p) } }.buttonStyle(RowStyle()).plain()
      }
    }
  }
  private func go(_ r: Route) { nav.open(r); chosen() }
  private func go(_ p: Pick) {
    switch p {
    case .project(let p): go(.project(p.id, .agents))
    case .session(let s), .written(_, let s): go(.session(s.id))
    case .all: every = true
    case .answer(let h, let s): nav.open(.session(s.id), spot: Spot(before: h.before, at: h.at, query: answers.query)); chosen()
    }
  }
}
private struct ProjectLine: View {
  let project: Project
  var body: some View { HStack(spacing: 13) { ProjectMark(project: project, size: 34); Text(project.name).font(.engraved(18, .headline)); Spacer() }.foregroundStyle(Color.ink).padding(.vertical, 8).contentShape(.rect) }
}
/// Eine Stelle, an der das Gesuchte steht, mit der Sitzung und wann es geschrieben wurde
private struct HitRow: View {
  let session: Session, text: String, at: Int64, query: String
  /// Die Zeile, die Enter öffnet, ist selbst hellgrün: Dort heben sich die Wörter auf der Tischfarbe ab
  let chosen: Bool
  @Environment(Store.self) private var store
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let big = type.isAccessibilitySize
    HStack(alignment: .top, spacing: 13) {
      ProjectMark(project: store.project(session.projectId), size: 34)
      VStack(alignment: .leading, spacing: 3) {
        Text(AttributedString(text).marked(query.sought(in: [text]), on: chosen ? .tisch : .gruenHell)).font(.body).lines(3)
        Text(session.title).font(.subheadline).foregroundStyle(Color.ink2).lines(2)
        if big { age }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !big { age }
    }
    .foregroundStyle(Color.ink).padding(.vertical, 9).contentShape(.rect).accessibilityElement(children: .combine)
  }
  private var age: some View { Text(Wording.ago(at)).font(.subheadline).foregroundStyle(Color.ink2).fixedSize() }
}

struct SearchTab: View {
  let active: Bool
  @Environment(Store.self) private var store
  @Environment(\.low) private var low
  @Environment(Nav.self) private var nav
  @State private var query = ""
  @State private var keys = SearchKeys()
  @FocusState private var focused: Bool
  var body: some View {
    VStack(spacing: 0) {
      VStack(spacing: 0) {
        if store.demo, !low { DemoStrip() }
        JumpField(text: $query, focused: $focused, keys: keys).padding(.horizontal, 12).padding(.vertical, 8)
      }
      .bar().lackHead()
      SearchModelView(query: $query, keys: keys)
    }
    .background(Color.tisch)
    .onChange(of: active, initial: true) { _, on in if on, let s = nav.seek { query = s; nav.seek = nil }; focused = on }
  }
}
/// Eingelassenes Suchfeld im Lack
struct JumpField: View {
  @Binding var text: String
  var focused: FocusState<Bool>.Binding
  let keys: SearchKeys
  var body: some View {
    HStack(spacing: 10) {
      Icon(.search, 18).foregroundStyle(Color.lackInk2)
      TextField(text: $text, prompt: Text(t("app.searchField")).foregroundStyle(Color.lackInk2)) { Text(t("palette.search")) }.focused(focused).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.go).onSubmit { keys.open() }.onKeyPress(.downArrow) { keys.move(1); return .handled }.onKeyPress(.upArrow) { keys.move(-1); return .handled }.foregroundStyle(Color.lackInk).tint(.lackGruen)
      if !text.isEmpty { Button { text = "" } label: { Icon(.close, 15).foregroundStyle(Color.lackInk2).frame(width: 34, height: 34).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(t("app.clear")) }
    }
    .padding(.leading, 12).padding(.trailing, 4).frame(minHeight: 44).recessed()
  }
}
