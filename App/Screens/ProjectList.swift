import SwiftUI
import WerkbankKern

/// Alle Projekte auf Lack: am Handy ein eigener Reiter, am Tablet der Baum in der Seitenleiste
struct ProjectList: View {
  /// Mit Bereichen zum Aufklappen
  let tree: Bool
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @AppStorage("onlyRunning") private var onlyRunning = false
  @State private var older = false
  @State private var open: Set<String> = []
  var body: some View {
    let shown = store.visible.filter { !onlyRunning || store.running[$0.id] != nil }
    let limit = Int64((Date.now.timeIntervalSince1970 - 30 * 86400) * 1000)
    let fresh = shown.filter { $0.pinned || $0.lastActivity > limit || store.running[$0.id] != nil }.sorted { ($0.pinned ? 0 : 1) < ($1.pinned ? 0 : 1) }
    let old = onlyRunning ? [] : shown.filter { p in !fresh.contains { $0.id == p.id } }
    return LazyVStack(alignment: .leading, spacing: 2) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 2) { title.lineLimit(1); Spacer(minLength: 8); toggle.lineLimit(1); plus }
        VStack(alignment: .leading, spacing: 0) { HStack(spacing: 2) { title; Spacer(minLength: 0); plus }; toggle.padding(.leading, -10) }
      }
      .padding(.leading, 8)
      if shown.isEmpty { Text(t(onlyRunning ? "sidebar.noneRunning" : "app.noProjects")).font(.subheadline).foregroundStyle(Color.lackInk2).padding(.horizontal, 8).padding(.vertical, 12) }
      ForEach(fresh, id: \.id) { row($0) }
      if !old.isEmpty {
        Button { withAnimation(.snappy(duration: 0.2)) { older.toggle() } } label: {
          HStack(spacing: 8) { Icon(older ? .down : .chevron, 14); Text(t("sidebar.olderProjects", ["n": old.count])).font(.subheadline); Spacer() }.foregroundStyle(Color.lackInk2).padding(.leading, 12).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(RowStyle())
        if older { ForEach(old, id: \.id) { row($0) } }
      }
    }
    .foregroundStyle(Color.lackInk).padding(.horizontal, tree ? 8 : 8)
    .onAppear { if tree, open.isEmpty, case .project(let p, _)? = nav.current { open.insert(p) } }
  }
  private var title: some View { Text(t("common.projects")).font(.engraved(tree ? 17 : 20, .headline)).accessibilityAddTraits(.isHeader) }
  private var toggle: some View {
    Button { onlyRunning.toggle() } label: {
      HStack(spacing: 6) { if onlyRunning { Icon(.check, 14) }; Text(t("sidebar.onlyRunning")).font(.subheadline) }.foregroundStyle(onlyRunning ? Color.lackInk : .lackInk2)
        .padding(.horizontal, 10).frame(minHeight: 32).background(onlyRunning ? Color.lackTief : .clear, in: .rect(cornerRadius: 6)).frame(minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(RowStyle()).accessibilityAddTraits(onlyRunning ? .isSelected : [])
  }
  @ViewBuilder private var plus: some View {
    if store.peers.contains(where: { $0.granted?.level == .work && $0.granted?.projects == .all }) { IconButton(.plus, t("sidebar.newProject")) { nav.sheet = .newProject } }
  }
  @ViewBuilder private func row(_ p: Project) -> some View {
    let on: Bool = { if tree, case .project(p.id, _)? = nav.current { true } else { false } }()
    HStack(spacing: 0) {
      if tree {
        IconButton(open.contains(p.id) ? .down : .chevron, t(open.contains(p.id) ? "sidebar.collapse" : "sidebar.expand", ["name": p.name]), size: 14) { withAnimation(.snappy(duration: 0.18)) { if open.remove(p.id) == nil { open.insert(p.id) } } }.frame(width: 30)
      }
      Button { nav.open(.project(p.id, .agents)) } label: { ProjectRow(project: p, large: !tree) }.buttonStyle(RowStyle()).pulls(.project(p))
    }
    .background(on ? Color.lackHoch : .clear, in: .rect(cornerRadius: 7))
    .contextMenu { ProjectMenu(project: p) }
    if tree, open.contains(p.id) { ProjectBranch(project: p) }
  }
}

struct ProjectRow: View {
  let project: Project, large: Bool
  @Environment(Store.self) private var store
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let run = store.running[project.id]
    HStack(spacing: large ? 13 : 9) {
      ProjectMark(project: project, size: large ? 34 : 26)
      VStack(alignment: .leading, spacing: 1) {
        Text(project.name).font(.engraved(large ? 18 : 16, .headline)).lines(2).foregroundStyle(project.offline ? Color.lackInk2 : .lackInk)
        if large, store.peers.count > 1, let pc = store.peer(project.peer) { Text(project.offline ? t("remote.tagOffline", ["name": pc.name]) : t("remote.tagOn", ["name": pc.name])).font(.footnote).foregroundStyle(Color.lackInk2).lines(1) }
        // In großer Schrift braucht der Name die ganze Breite
        if type.isAccessibilitySize { HStack(spacing: 9) { counts(run) } }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !type.isAccessibilitySize { counts(run) }
    }
    .padding(.leading, large ? 8 : 0).padding(.trailing, 8).padding(.vertical, large ? 9 : 5).frame(minHeight: 44).contentShape(.rect)
    .accessibilityElement(children: .ignore).accessibilityLabel(spoken(run)).accessibilityAddTraits(.isButton)
  }
  @ViewBuilder private func counts(_ run: Store.Tally?) -> some View {
    if let n = run?.needs, n > 0 { Badge(n: n, yellow: true) }
    if let n = run?.live, n > 0 { Badge(n: n) } else if run == nil, project.lastActivity > 0 { Text(Wording.ago(project.lastActivity)).font(.footnote).foregroundStyle(Color.lackInk2).fixedSize() }
  }
  private func spoken(_ r: Store.Tally?) -> String {
    var s = [r.map { t("home.pegRunning", ["project": project.name, "n": $0.live]) } ?? t("home.pegIdle", ["project": project.name])]
    if let n = r?.needs, n > 0 { s.append(t("sidebar.needsTip", ["n": n])) }
    if let pc = store.peer(project.peer), store.peers.count > 1 { s.append(t(project.offline ? "remote.tagOffline" : "remote.tagOn", ["name": pc.name])) }
    return s.joined(separator: ", ")
  }
}

/// Zweig eines Projekts in der Seitenleiste: laufende Sitzungen, darunter die Bereiche, in denen etwas liegt
private struct ProjectBranch: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let _ = (store.sessions, store.finds, store.apps)
    let b = store.client.board(project: project.id, limit: 4), counts = store.client.counts(project: project.id)
    VStack(alignment: .leading, spacing: 0) {
      ForEach(b.needs + b.working + b.rest, id: \.id) { s in
        Button { nav.open(.session(s.id)) } label: {
          HStack(spacing: 9) {
            AgentSign(look: s.look, size: 15, onLack: true)
            Text(s.title).font(.subheadline).lineLimit(1).foregroundStyle(nav.current == .session(s.id) ? Color.ink : s.state == .parked ? .lackInk2 : .lackInk).frame(maxWidth: .infinity, alignment: .leading)
            Text(Wording.ago(s.lastActivity)).font(.footnote).foregroundStyle(nav.current == .session(s.id) ? Color.ink2 : .lackInk2).fixedSize()
          }
          .padding(.horizontal, 9).frame(minHeight: 36).background(nav.current == .session(s.id) ? Color.tisch : .clear, in: .rect(cornerRadius: 6)).contentShape(.rect)
          .accessibilityElement(children: .ignore).accessibilityLabel(Wording.spoken(s, project: nil)).accessibilityAddTraits(.isButton)
        }
        .buttonStyle(RowStyle()).hoverEffect(.highlight).pulls(.session(s))
        .contextMenu { SessionActions(session: s, store: store, nav: nav).menu() }
      }
      ForEach(store.shells(project.id), id: \.id) { x in
        let r = Route.shell(pty: x.id, project: project.id), on = nav.current == r
        Button { nav.open(r) } label: {
          HStack(spacing: 9) { Icon(.terminal, 15); Text(x.name).font(.subheadline).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
            .foregroundStyle(on ? Color.ink : .lackInk).padding(.horizontal, 9).frame(minHeight: 36).background(on ? Color.tisch : .clear, in: .rect(cornerRadius: 6)).contentShape(.rect)
        }
        .buttonStyle(RowStyle()).hoverEffect(.highlight).shellActions(x, store, nav)
      }
      ForEach(Area.allCases.filter { $0.count(counts) > 0 }, id: \.self) { a in
        Button { nav.open(.project(project.id, a)) } label: {
          HStack(spacing: 9) { Icon(a.glyph, 15); Text(t("common.\(a.rawValue)")).font(.subheadline); Spacer(); Text(a.count(counts).formatted()).font(.footnote).monospacedDigit() }
            .foregroundStyle(Color.lackInk2).padding(.horizontal, 9).frame(minHeight: 36).contentShape(.rect)
        }
        .buttonStyle(RowStyle()).hoverEffect(.highlight)
      }
    }
    .padding(.leading, 26).padding(.bottom, 6)
  }
}

struct ProjectsTab: View {
  @Environment(Store.self) private var store
  var body: some View {
    VStack(spacing: 0) {
      if store.demo { DemoStrip() }
      ScrollView { ProjectList(tree: false).padding(.top, 6).padding(.bottom, 20) }
    }
    .background { Lacquer().ignoresSafeArea() }.foregroundStyle(Color.lackInk).environment(\.onLacquer, true)
  }
}
