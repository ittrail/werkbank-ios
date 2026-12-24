import SwiftUI
import WerkbankKern

/// Je gekoppeltem PC ein Schild mit Zustand, Recht und Punktfarbe
struct ConnectionsScreen: View {
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    Page(t("remote.title")) {
      IconButton(.gear, t("common.settings")) { nav.open(.settings) }
    } content: {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          ForEach(store.peers, id: \.id) { PeerPlate(peer: $0) }
          if store.peers.isEmpty { Blank(t("app.noPeers"), t("app.noPeersText")).padding(.horizontal, -20) }
          Button { nav.sheet = .pair } label: { IconLabel(t("app.connect"), .scan) }.buttonStyle(.plate(.main, wide: !nav.wide))
          Text(t("remote.proxySees")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 640, alignment: .leading).padding(16).frame(maxWidth: .infinity, alignment: nav.wide ? .leading : .center)
      }
    }
  }
}

private struct PeerPlate: View {
  let peer: Peer
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  @State private var renaming = false
  @State private var name = ""
  var body: some View {
    let mine = store.projects.filter { $0.peer == peer.id && !$0.hidden }
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 9) {
        HStack(spacing: 6) {
          NamePlate(dim: peer.status == .offline || peer.status == .removed) {
            HStack(spacing: 8) { if !peer.color.isEmpty { PeerDot(color: peer.color, size: 11) }; Text(peer.name).lines(2) }
          }
          .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
          IconButton(.pen, t("remote.rename", ["name": peer.name]), size: 17) { name = peer.name; renaming = true }
          Spacer(minLength: 0)
        }
        HStack(spacing: 9) { LinkMark(state: mark, size: 19); Text(status).font(.subheadline).fixedSize(horizontal: false, vertical: true) }.accessibilityElement(children: .combine)
      }
      .padding(12).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Color.lackInk).background { Lacquer() }
      if !mine.isEmpty {
        ScrollView(.horizontal) {
          HStack(spacing: 10) { ForEach(mine, id: \.id) { p in Button { nav.open(.project(p.id, .agents)) } label: { ProjectMark(project: p, size: 40, hung: true).frame(minWidth: 44, minHeight: 44) }.buttonStyle(RowStyle()).accessibilityLabel(p.name) } }.padding(.horizontal, 12).padding(.vertical, 12)
        }
        .scrollIndicators(.hidden).sideways().background { Pegboard() }
      }
      VStack(alignment: .leading, spacing: 12) {
        if let long = explain { Text(long).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
        if let g = peer.granted, peer.status != .removed {
          VStack(alignment: .leading, spacing: 2) {
            Text(g.projects == .all ? t("remote.sumAll", ["n": mine.count]) : g.projects == .selection ? t("remote.sumSome", ["n": mine.count]) : t("remote.sumNone")).font(.body.weight(.semibold))
            Text(t(g.level == .work ? "remote.youWork" : "remote.youView")).font(.subheadline).foregroundStyle(Color.ink2)
          }
          .accessibilityElement(children: .combine)
          VStack(alignment: .leading, spacing: 4) {
            Text(t("remote.dotColor")).font(.subheadline).foregroundStyle(Color.ink2)
            FlowRow(spacing: 0) {
              ForEach(dotColors, id: \.hex) { c in
                let on = c.hex.caseInsensitiveCompare(peer.color) == .orderedSame
                Button { store.client.updatePeer(id: peer.id, name: nil, color: c.hex) } label: {
                  ZStack {
                    if c.hex.isEmpty { Circle().strokeBorder(Color.ink, lineWidth: 1.5).frame(width: 21, height: 21); Icon(.close, 12) } else { PeerDot(color: c.hex, size: 19) }
                    if on { Circle().strokeBorder(Color.ink, lineWidth: 2).frame(width: 31, height: 31) }
                  }
                  .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(t(c.key)).accessibilityAddTraits(on ? .isSelected : [])
              }
            }
            .padding(.leading, -10).accessibilityElement(children: .contain).accessibilityLabel(t("remote.dotColor"))
          }
        }
        if peer.proxyLocked { CodeField { try store.client.setProxyCode(proxy: peer.proxy, code: $0) } }
        Button { cut() } label: { Text(t(peer.status == .removed ? "remote.dismiss" : "remote.cut")) }.buttonStyle(.plate)
      }
      .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.tisch2)
    }
    .foregroundStyle(Color.ink).clipShape(.rect(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color.linie2.opacity(0.7)) }
    .alert(t("remote.renameField", ["name": peer.name]), isPresented: $renaming) {
      TextField(t("project.name"), text: $name)
      Button(t("common.save")) { store.client.updatePeer(id: peer.id, name: name, color: nil) }
      Button(t("common.cancel"), role: .cancel) {}
    }
  }
  private var mark: LinkMark.State { peer.status == .connected ? .on : peer.status == .connecting ? .dial : .off }
  private var status: String {
    if peer.saidRemoved { return t("remote.saidRemoved") }
    return switch peer.status {
    case .connected: t("remote.on"); case .connecting: t("remote.dialing"); case .versions: t("remote.versions"); case .removed: t("remote.removed")
    case .offline: peer.lastSeen > 0 ? t("remote.offlineSince", ["when": Wording.clock(peer.lastSeen)]) : t("app.offline")
    }
  }
  private var explain: String? {
    if peer.status == .versions { return t("remote.versionsText") }
    if peer.status == .removed { return t("remote.removedText", ["name": peer.name]) }
    if peer.saidRemoved { return t("remote.saidRemovedText", ["name": peer.name]) }
    return peer.status == .connected ? nil : peer.proxyError.map { sentence($0) }
  }
  private func cut() {
    if peer.status == .removed { store.client.removePeer(id: peer.id); return }
    nav.question = Question(title: t("remote.cutTitle", ["name": peer.name]), text: t("app.cutText", ["name": peer.name]), go: t("remote.cutGo"), keep: t("remote.cutKeep")) { [store, nav, peer] in
      let gone = Set(store.projects.filter { $0.peer == peer.id }.map(\.id))
      nav.drop { r in switch r { case .project(let p, _), .shell(_, let p), .web(let p, _, _), .meeting(_, let p): gone.contains(p); case .session(let s): store.session(s).map { gone.contains($0.projectId) } ?? true; case .asset(let a): store.client.asset(id: a).map { gone.contains($0.projectId) } ?? true; default: false } }
      store.client.removePeer(id: peer.id)
    }
  }
}

/// Zugangscode für einen Proxy. Er ist ein Geheimnis: verdeckt getippt, nach dem Speichern vergessen und nie wieder angezeigt.
struct CodeField: View {
  /// Gleich zum Tippen bereit, wo es um nichts anderes geht
  var now = false
  let save: (String) throws -> Void
  @State private var code = ""
  @State private var problem: String?
  @FocusState private var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(t("remote.code")).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
      ViewThatFits(in: .horizontal) { HStack(spacing: 10) { field.frame(minWidth: 180); go.fixedSize(horizontal: true, vertical: false) }; VStack(alignment: .leading, spacing: 10) { field; go } }
      if let problem { Note(problem) }
    }
    .onAppear { if now { focused = true } }
  }
  private var field: some View { SecureField("", text: $code).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.oneTimeCode).submitLabel(.done).onSubmit(run).focused($focused).field(focused: focused).accessibilityLabel(t("remote.code")) }
  private var go: some View { Button(t("app.enterCode"), action: run).buttonStyle(.plate(.main)).disabled(code.isEmpty) }
  private func run() { guard !code.isEmpty else { return }; do { try save(code); problem = nil; code = ""; focused = false } catch { problem = sentence(error) } }
}
