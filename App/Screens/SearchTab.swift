import SwiftUI
import WerkbankKern

/// Tasten aus dem Suchfeld: Pfeile wählen, die Eingabetaste öffnet
@MainActor @Observable final class SearchKeys { fileprivate(set) var at = 0; fileprivate(set) var go = 0; func open() { go += 1 }; func move(_ by: Int) { at = max(0, at + by) } }

/// Suchen und Springen: Titel sofort, darunter Treffer in allem, was man je geschrieben hat
struct SearchModelView: View {
  @Binding var query: String
  let keys: SearchKeys
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @State private var found = Found(projects: [], sessions: [])
  @State private var hits: [SearchHit] = []
  @State private var searching = false
  /// Fürs Sprungfeld am Tablet: schließt es nach der Wahl
  var chosen: () -> Void = {}
  var body: some View {
    let q = query.trimmingCharacters(in: .whitespaces), all = routes(q), at = nav.wide && !q.isEmpty ? all[safe: min(keys.at, all.count - 1)] : nil
    TableList {
      if q.isEmpty { recent } else {
        ForEach(found.projects, id: \.id) { p in
          Button { go(.project(p.id, .agents)) } label: { HStack(spacing: 13) { ProjectMark(project: p, size: 34); Text(p.name).font(.engraved(18, .headline)); Spacer() }.foregroundStyle(Color.ink).padding(.vertical, 8).contentShape(.rect) }.buttonStyle(RowStyle()).background { Marked(on: at == .project(p.id, .agents)) }.plain()
        }
        ForEach(found.sessions, id: \.id) { s in Button { go(.session(s.id)) } label: { SessionRow(session: s).padding(.vertical, 8) }.buttonStyle(RowStyle()).background { Marked(on: at == .session(s.id)) }.plain() }
        if !hits.isEmpty {
          SectionTitle(t("app.written")).plain(top: 18, bottom: 4)
          ForEach(hits, id: \.self) { h in if let s = store.session(h.sessionId) { Button { go(.session(s.id)) } label: { HitRow(session: s, hit: h, query: q) }.buttonStyle(RowStyle()).plain() } }
        }
        if searching { ProgressView().frame(maxWidth: .infinity).plain(top: 14) }
        else if found.projects.isEmpty, found.sessions.isEmpty, hits.isEmpty { Text(t("palette.none")).foregroundStyle(Color.ink2).plain(top: 16) }
        if let p = store.peers.first(where: { $0.indexing < 1 && $0.status == .connected }) { Text(t("app.indexing", ["name": p.name, "percent": Int(p.indexing * 100)])).font(.footnote).foregroundStyle(Color.ink2).plain(top: 14) }
      }
    }
    .scrollDismissesKeyboard(.immediately)
    .onChange(of: keys.go) { if let r = all[safe: min(keys.at, all.count - 1)] { go(r) } }
    .task(id: q) {
      keys.at = 0
      guard !q.isEmpty else { found = Found(projects: [], sessions: []); hits = []; searching = false; return }
      let c = store.client
      let f = await Task.detached(priority: .userInitiated) { c.jump(query: q, limit: 30) }.value
      guard !Task.isCancelled else { return }
      found = f
      guard q.count > 1 else { hits = []; return }
      searching = true
      // Die Volltextsuche fragt die PCs: erst, wenn die Finger ruhen
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      let h = (try? await c.search(query: q)) ?? []
      guard !Task.isCancelled else { return }
      hits = h; searching = false
    }
  }
  @ViewBuilder private var recent: some View {
    let known = store.recent.filter { store.session($0) != nil || store.project($0) != nil }
    if known.isEmpty { Text(t("app.searchHint")).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).plain(top: 16) }
    else {
      SectionTitle(t("app.lastOpened")).plain(top: 16, bottom: 4)
      ForEach(known, id: \.self) { id in
        if let s = store.session(id) { Button { go(.session(id)) } label: { SessionRow(session: s).padding(.vertical, 8) }.buttonStyle(RowStyle()).plain() }
        else if let p = store.project(id) { Button { go(.project(id, .agents)) } label: { HStack(spacing: 13) { ProjectMark(project: p, size: 34); Text(p.name).font(.engraved(18, .headline)); Spacer() }.foregroundStyle(Color.ink).padding(.vertical, 8).contentShape(.rect) }.buttonStyle(RowStyle()).plain() }
      }
    }
  }
  private func go(_ r: Route) { nav.open(r); chosen() }
  /// Alles Anwählbare in der Reihenfolge am Schirm
  private func routes(_ q: String) -> [Route] {
    q.isEmpty ? store.recent.compactMap { store.session($0) != nil ? .session($0) : store.project($0) != nil ? .project($0, .agents) : nil }
      : found.projects.map { .project($0.id, .agents) } + found.sessions.map { .session($0.id) } + hits.filter { store.session($0.sessionId) != nil }.map { .session($0.sessionId) }
  }
}
private struct Marked: View { let on: Bool; var body: some View { if on { RoundedRectangle(cornerRadius: 7).fill(Color.gruenHell).padding(.horizontal, -8) } } }

private struct HitRow: View {
  let session: Session, hit: SearchHit, query: String
  @Environment(Store.self) private var store
  var body: some View {
    HStack(alignment: .top, spacing: 13) {
      ProjectMark(project: store.project(session.projectId), size: 34)
      VStack(alignment: .leading, spacing: 3) {
        Text(marked).font(.body).lines(3)
        Text(session.title).font(.subheadline).foregroundStyle(Color.ink2).lines(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(Wording.ago(hit.at)).font(.subheadline).foregroundStyle(Color.ink2).fixedSize()
    }
    .foregroundStyle(Color.ink).padding(.vertical, 9).contentShape(.rect).accessibilityElement(children: .combine)
  }
  private var marked: AttributedString {
    var s = AttributedString(hit.text)
    if let r = s.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) { s[r].backgroundColor = .gruenHell; s[r].font = .body.weight(.semibold) }
    return s
  }
}

struct SearchTab: View {
  let active: Bool
  @Environment(Store.self) private var store
  @Environment(\.low) private var low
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
    .onChange(of: active, initial: true) { _, on in focused = on }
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
