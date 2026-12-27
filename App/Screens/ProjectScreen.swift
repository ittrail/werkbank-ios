import SwiftUI
import WerkbankKern

/// Ein Projekt: Marke, Name, PC und Ordner, darunter die Bereiche wie am Desktop. Leere stehen am Ende und leiser.
struct ProjectScreen: View {
  let id: String, area: Area
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.inPane) private var pane
  @Environment(\.dynamicTypeSize) private var type
  @State private var chosen: Area?
  var body: some View {
    if let p = store.project(id) { screen(p) } else { Page { HeadTitle(t("common.project")) } trail: {} content: { NotShown(id: id, title: "ios.projectNotShown") } }
  }
  private func screen(_ p: Project) -> some View {
    let _ = (store.finds, store.apps, store.sessions, store.plans)
    let c = store.client.counts(project: id), now = chosen ?? area, r = store.rights(id)
    return Page {
      HStack(spacing: 12) {
        ProjectMark(project: p, size: 40)
        VStack(alignment: .leading, spacing: 1) {
          Text(p.name).font(.engraved(20, .title3)).lineLimit(2).accessibilityAddTraits(.isHeader)
          // Wird es eng, kürzt sich nur der Ordner. Auf welchem PC es liegt, muss immer dastehen.
          let place = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0)), pc = store.peer(p.peer)?.name.nonEmpty
          place {
            if let pc { Text(type.isAccessibilitySize || p.root.isEmpty ? pc : pc + ", ").layoutPriority(1) }
            if !p.root.isEmpty { Text(p.root).truncationMode(.middle) }
          }
          .font(.footnote).lineLimit(1).foregroundStyle(pane ? Color.ink2 : .lackInk2)
        }
      }
      .padding(.vertical, 6).accessibilityElement(children: .ignore).accessibilityLabel([p.name, store.peer(p.peer)?.name, p.root].compactMap { $0?.nonEmpty }.joined(separator: ", ")).accessibilityAddTraits(.isHeader)
    } trail: {
      if pane, r.work { Button { nav.sheet = .newAgent(project: id, cwd: nil) } label: { IconLabel(t("project.newAgent"), .plus) }.buttonStyle(.plate(.main)) }
      Menu { ProjectMenu(project: p) } label: { Icon(.dots, 20).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel(t("common.moreAbout", ["name": p.name]))
    } content: {
      VStack(spacing: 0) {
        AreaTabs(area: Binding { now } set: { chosen = $0; nav.swap(.project(id, area), for: .project(id, $0)) }, counts: c)
        if p.offline, let why = store.why(r, id) { Note(why).padding(.horizontal, 16).padding(.top, 12) }
        Group {
          switch now {
          case .agents: AgentsArea(project: p)
          case .assets: AssetsArea(project: p)
          case .apps: AppsArea(project: p)
          case .sitebin: SitesArea(project: p)
          case .links: LinksArea(project: p)
          case .contacts: ContactsArea(project: p)
          case .meetings: MeetingsArea(project: p)
          case .plans: PlansArea(project: p)
          }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        if r.work { if !pane { Button { nav.sheet = .newAgent(project: id, cwd: nil) } label: { IconLabel(t("project.newAgent"), .plus) }.buttonStyle(.plate(.main, wide: true)).bar().padding(.horizontal, 16).padding(.vertical, 10).background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) } } }
        else if r.online, let why = store.why(r, id) { Note(why, .eye).padding(10).background(Color.tisch2) }
      }
    }
  }
}

private struct AreaTabs: View {
  @Binding var area: Area
  let counts: Counts
  var body: some View {
    let sorted = Area.allCases.enumerated().sorted { a, b in let x = a.element.count(counts) == 0 && a.offset > 0, y = b.element.count(counts) == 0 && b.offset > 0; return x == y ? a.offset < b.offset : !x }.map(\.element)
    // Der erste Eintrag rückt einen leeren Bereich nach vorne: Der gewählte bleibt trotzdem im Bild
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        HStack(spacing: 2) {
          ForEach(sorted, id: \.self) { a in
            let n = a.count(counts), on = a == area
            Button { area = a } label: {
              HStack(spacing: 7) {
                Text(t("common.\(a.rawValue)")).font(.subheadline.weight(on ? .semibold : .regular))
                if n > 0 { Text(n.formatted(.number.locale(Texts.current.locale))).font(.footnote).monospacedDigit().foregroundStyle(Color.ink2) }
              }
              .foregroundStyle(on ? Color.ink : .ink2).padding(.horizontal, 11).frame(minHeight: 46).overlay(alignment: .bottom) { if on { Color.gruen.frame(height: 3) } }.contentShape(.rect)
            }
            .buttonStyle(RowStyle()).hoverEffect(.highlight).accessibilityAddTraits(on ? .isSelected : []).id(a).accessibilityShowsLargeContentViewer { Text(t("common.\(a.rawValue)")) }
          }
        }
        .padding(.horizontal, 8)
      }
      .scrollIndicators(.hidden).sideways().onChange(of: [area] + sorted, initial: true) { proxy.scrollTo(area, anchor: .center) }
    }
    .bar().background(Color.tisch).overlay(alignment: .bottom) { Color.linie.frame(height: 1) }
    .accessibilityElement(children: .contain).accessibilityLabel(t("project.sections"))
  }
}

/// Liste auf dem Tisch
struct TableList<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View { List { content }.listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 1).contentMargins(.bottom, 20, for: .scrollContent) }
}

private struct AgentsArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @State private var limit: UInt32 = 60
  var body: some View {
    let _ = store.sessions
    let b = store.client.board(project: project.id, limit: limit), shells = store.shells(project.id)
    if b.needs.isEmpty, b.working.isEmpty, b.rest.isEmpty, shells.isEmpty { Blank(t("project.agentsEmpty"), t("project.agentsEmptyText")) } else {
      TableList {
        ForEach(shells, id: \.id) { s in
          Button { nav.open(.shell(pty: s.id, project: project.id)) } label: { HStack(spacing: 11) { Icon(.terminal, 18); Text(s.name).frame(maxWidth: .infinity, alignment: .leading); Icon(.chevron, 14).foregroundStyle(Color.ink2) }.frame(minHeight: 48).contentShape(.rect) }.buttonStyle(RowStyle()).shellActions(s, store, nav).plain()
        }
        ForEach(b.needs + b.working + b.rest, id: \.id) { s in
          Button { nav.open(.session(s.id)) } label: { AgentRow(session: s).padding(.vertical, 10) }.buttonStyle(RowStyle()).pulls(.session(s)).sessionActions(s, store, nav).plain()
        }
        if b.more > 0 { Button(t("project.moreSessions", ["n": Int(b.more)])) { limit += 200 }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.gruen).frame(minHeight: 48).buttonStyle(.plain).plain() }
      }
    }
  }
}
/// Im Projekt braucht es keine Marke; dafür steht der Zustand in Worten da
private struct AgentRow: View {
  let session: Session
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      AgentSign(look: session.look, size: 18).padding(.top, 2)
      VStack(alignment: .leading, spacing: 3) {
        Text(session.title).font(.body.weight(.medium)).lines(2)
        if session.state != .parked { Text(Wording.state(session)).font(.subheadline) }
        if let p = session.lastPrompt.nonEmpty { Text(p).font(.subheadline).foregroundStyle(Color.ink2).lineLimit(type.isAccessibilitySize ? 3 : 2) }
        if type.isAccessibilitySize { age }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if !type.isAccessibilitySize { age }
    }
    .foregroundStyle(Color.ink).contentShape(.rect).accessibilityElement(children: .ignore).accessibilityLabel(Wording.spoken(session, project: nil)).accessibilityAddTraits(.isButton)
  }
  private var age: some View { Text(Wording.ago(session.lastActivity)).font(.subheadline).monospacedDigit().foregroundStyle(Color.ink2).fixedSize() }
}

private struct AppsArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let _ = store.apps
    let apps = store.client.apps(project: project.id), scripts = store.client.scripts(project: project.id), work = store.rights(project.id).work
    if apps.isEmpty, scripts.isEmpty { Blank(t("project.appsEmpty"), t("app.appsEmptyText")) } else {
      TableList {
        ForEach(apps, id: \.id) { a in
          Button { nav.open(.web(project: project.id, url: a.url, title: a.title.nonEmpty ?? a.process)) } label: {
            HStack(spacing: 12) {
              Icon(.apps, 20)
              VStack(alignment: .leading, spacing: 2) {
                Text(a.title.nonEmpty ?? a.process).font(.body.weight(.medium))
                Text(a.sessionId.flatMap { store.session($0)?.title }.map { t("project.appBySession", ["process": a.process, "title": $0]) } ?? a.process).font(.subheadline).foregroundStyle(Color.ink2).lines(2)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              Text(":\(String(a.port))").font(.mono(13)).foregroundStyle(Color.ink2)
            }
            .padding(.vertical, 11).contentShape(.rect)
          }
          .buttonStyle(RowStyle()).disabled(!work)
          .pulls(work ? Pull(name: a.title.nonEmpty ?? a.process, route: .web(project: project.id, url: a.url, title: a.title.nonEmpty ?? a.process), gift: .text(a.url, project: project.id)) : nil).plain()
        }
        if !work, let pc = store.peer(project.peer) { Note(t("project.farApps"), .eye).plain(top: 8).accessibilityHint(pc.name) }
        if !scripts.isEmpty {
          SectionTitle(t("project.scripts")).plain(top: 20, bottom: 6)
          ForEach(scripts, id: \.self) { s in
            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 2) { Text(s.command).font(.mono(14, .body)); Text(s.dir).font(.footnote).foregroundStyle(Color.ink2).lines(1).truncationMode(.head) }.frame(maxWidth: .infinity, alignment: .leading)
              if work { Button(t("project.scriptStart")) { start(s) }.buttonStyle(.plate).accessibilityLabel(t("sidebar.run", ["command": s.command])) }
            }
            .padding(.vertical, 6).plain()
          }
        }
      }
    }
  }
  private func start(_ s: Script) { let size = Console.lastSize; Task { [nav] in await store.act { let pty = try await $0.openShell(project: s.projectId, cwd: s.dir, command: s.command, cols: size.cols, rows: size.rows); await nav.open(.shell(pty: pty, project: s.projectId)) } } }
}

private struct SitesArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.openURL) private var openURL
  @State private var shown: [String: String] = [:]
  var body: some View {
    let _ = store.finds
    let sites = store.client.sites(project: project.id), work = store.rights(project.id).work
    TableList {
      if sites.isEmpty { Blank(t("project.sitesEmpty"), t("project.sitesEmptyText")).listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(Color.tisch) }
      ForEach(sites, id: \.id) { s in
        VStack(alignment: .leading, spacing: 8) {
          Button { if let u = browsable(s.url) { openURL(u) } } label: {
            HStack(spacing: 12) {
              Icon(.sitebin, 20)
              VStack(alignment: .leading, spacing: 2) { Text(s.name).font(.body.weight(.medium)); Text(host(s.url)).font(.subheadline).foregroundStyle(Color.ink2).lines(1).truncationMode(.middle) }.frame(maxWidth: .infinity, alignment: .leading)
              Icon(.external, 16).foregroundStyle(Color.ink2)
            }
            .contentShape(.rect)
          }
          .buttonStyle(RowStyle()).accessibilityHint(t("app.opensBrowser")).pulls(Pull(name: s.name, route: nil, gift: .text(s.url, project: project.id)))
          if s.isProtected || s.hasPassword {
            HStack(spacing: 4) {
              Icon(.lock, 15).foregroundStyle(Color.ink2)
              if s.hasPassword, work {
                Text(shown[s.id] ?? "••••••••").font(.mono(14, .subheadline)).textSelection(.enabled).privacySensitive().padding(.horizontal, 6).accessibilityLabel(shown[s.id] ?? t("project.passwordProtected"))
                IconButton(.eye, t(shown[s.id] == nil ? "project.passwordShow" : "project.passwordHide"), size: 17) { if shown.removeValue(forKey: s.id) == nil { password(s) { shown[s.id] = $0 } } }
                IconButton(.copy, t("sidebar.copyPassword", ["name": s.name]), size: 17) { password(s) { copy($0, store, secret: true) } }
              } else { Text(t("project.passwordProtected")).font(.subheadline).foregroundStyle(Color.ink2).padding(.leading, 6) }
            }
            .padding(.leading, 32)
          }
        }
        .padding(.vertical, 9).plain()
        .contextMenu { menu(s, work) }
        .swipeActions { if work { Button { nav.sheet = .site(project: project.id, s) } label: { MenuItem(t("project.edit"), .pen) }.tint(.lackTief) } }
      }
      if work { AddRow(t("project.siteAdd")) { nav.sheet = .site(project: project.id, nil) } }
    }
    .onDisappear { shown = [:] }
  }
  private func password(_ s: Site, _ then: @escaping (String) -> Void) { Task { do { then(try await store.client.sitePassword(site: s.id)) } catch { store.fail(error) } } }
  @ViewBuilder private func menu(_ s: Site, _ work: Bool) -> some View {
    Button { copy(s.url, store) } label: { MenuItem(t("project.copyAddress"), .copy) }
    if let u = URL(string: s.url) { ShareLink(item: u) { MenuItem(t("app.share"), .share) } }
    if let u = browsable(s.editUrl) { Button { openURL(u) } label: { MenuItem(t("project.siteEdit"), .external) } }
    if work {
      Button { nav.sheet = .give(.text(t("project.siteGive", ["name": s.name, "url": s.url]), project: project.id)) } label: { MenuItem(t("project.giveAgentMenu"), .give) }
      Button { nav.sheet = .site(project: project.id, s) } label: { MenuItem(t("project.siteChange"), .pen) }
      Button { Task { if await store.act({ try await $0.removeSite(site: s.id) }) { store.tell(t("project.siteRemoved", ["name": s.name]), undo: s.id) } } } label: { MenuItem(t("project.siteRemove"), .close) }
    }
  }
}
func host(_ u: String) -> String { let h = URL(string: u)?.host() ?? u; return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }

/// Letzte Zeile einer Liste: etwas eintragen
struct AddRow: View {
  let text: String, run: () -> Void
  init(_ text: String, run: @escaping () -> Void) { self.text = text; self.run = run }
  var body: some View { Button(action: run) { IconLabel(text, .plus) }.buttonStyle(.plate).plain(top: 14, bottom: 6) }
}

private struct LinksArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.openURL) private var openURL
  @State private var query = ""
  var body: some View {
    let _ = store.finds
    let all = store.client.links(project: project.id), work = store.rights(project.id).work
    let hit = query.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.url.localizedCaseInsensitiveContains(query) }
    let pinned = hit.filter { $0.pinned || $0.manual }, found = hit.filter { !($0.pinned || $0.manual) }
    TableList {
      if all.isEmpty { Blank(t("project.linksEmpty"), t("project.linksEmptyText")).listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(Color.tisch) }
      if all.count > 8 { SearchField(text: $query, hint: t("project.linksSearch")).plain(top: 12, bottom: 4) }
      if !all.isEmpty, hit.isEmpty { Text(t("project.linksNoMatch")).foregroundStyle(Color.ink2).plain(top: 12) }
      if !pinned.isEmpty { SectionTitle(t("project.linksPinned")).plain(top: 16, bottom: 2); ForEach(pinned, id: \.id) { row($0, work) } }
      if !found.isEmpty { SectionTitle(t("project.linksFound")).plain(top: 18, bottom: 2); ForEach(found, id: \.id) { row($0, work) } }
      if work { AddRow(t("project.linkAdd")) { nav.sheet = .link(project: project.id, nil) } }
    }
  }
  private func row(_ l: WebLink, _ work: Bool) -> some View {
    HStack(spacing: 4) {
      Button { if let u = browsable(l.url) { openURL(u) } } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(l.title.nonEmpty ?? host(l.url)).font(.body.weight(.medium)).lines(2)
          Text(l.url.replacing(/^https?:\/\//, with: "")).font(.subheadline).foregroundStyle(Color.ink2).lines(1).truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 9).contentShape(.rect)
      }
      .buttonStyle(RowStyle()).accessibilityHint(t("app.opensBrowser")).pulls(Pull(name: l.title.nonEmpty ?? host(l.url), route: nil, gift: .text(l.url, project: project.id)))
      if work {
        Button { store.run { try await $0.pinLink(link: l.id, pinned: !l.pinned) } } label: { Icon(.star, 19, filled: l.pinned).foregroundStyle(l.pinned ? Color.gruen : .ink2).frame(width: 44, height: 44).contentShape(.rect) }
          .buttonStyle(PressStyle()).accessibilityLabel(t(l.pinned ? "project.linkUnpin" : "project.linkPin")).accessibilityValue(l.title)
      }
    }
    .plain()
    .contextMenu {
      Button { copy(l.url, store) } label: { MenuItem(t("project.copyAddress"), .copy) }
      if let u = URL(string: l.url) { ShareLink(item: u) { MenuItem(t("app.share"), .share) } }
      if let s = l.sessionId { Button { nav.open(.session(s)) } label: { MenuItem(t("project.linkSession"), .agents) } }
      if work {
        Button { nav.sheet = .give(.text(l.url, project: project.id)) } label: { MenuItem(t("project.giveAgentMenu"), .give) }
        Button { nav.sheet = .link(project: project.id, l) } label: { MenuItem(t("project.edit"), .pen) }
        Button { Task { if await store.act({ try await $0.removeLink(link: l.id) }) { store.tell(t("project.linkRemoved"), undo: l.id) } } } label: { MenuItem(t("project.remove"), .close) }
      }
    }
  }
}

private struct ContactsArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.openURL) private var openURL
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let _ = store.finds
    let list = store.client.contacts(project: project.id), work = store.rights(project.id).work
    TableList {
      if list.isEmpty { Blank(t("project.contactsEmpty"), t("project.contactsEmptyText")).listRowInsets(.init()).listRowSeparator(.hidden).listRowBackground(Color.tisch) }
      ForEach(list, id: \.id) { c in
        VStack(alignment: .leading, spacing: 8) {
          VStack(alignment: .leading, spacing: 2) {
            Text(c.name).font(.engraved(18, .headline))
            if let w = [c.role, c.company].compactMap(\.nonEmpty).joined(separator: ", ").nonEmpty { Text(w).font(.subheadline).foregroundStyle(Color.ink2) }
          }
          .accessibilityElement(children: .combine)
          if !c.note.isEmpty { Text(c.note).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
          let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
          layout {
            if !c.phone.isEmpty { Button { call("tel", c.phone) } label: { IconLabel(t("app.call"), .call) }.buttonStyle(.plate).accessibilityLabel(t("app.callName", ["name": c.name])) }
            if !c.email.isEmpty { Button { call("mailto", c.email) } label: { IconLabel(t("app.write"), .mail) }.buttonStyle(.plate).accessibilityLabel(t("app.writeName", ["name": c.name])) }
          }
        }
        .padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .bottom) { Color.linie.frame(height: 1) }
        .pulls(Pull(name: c.name, route: .project(project.id, .contacts), gift: .text(contactText(c), project: project.id))).plain()
        .contextMenu {
          if !c.email.isEmpty { Button { copy(c.email, store) } label: { MenuItem(t("project.copyEmail"), .copy) } }
          if !c.phone.isEmpty { Button { copy(c.phone, store) } label: { MenuItem(t("app.copyPhone"), .copy) } }
          if work {
            Button { nav.sheet = .give(.text(contactText(c), project: project.id)) } label: { MenuItem(t("project.giveAgentMenu"), .give) }
            Button { nav.sheet = .contact(project: project.id, c) } label: { MenuItem(t("project.edit"), .pen) }
            Button { Task { if await store.act({ try await $0.removeContact(contact: c.id) }) { store.tell(t("project.contactRemoved", ["name": c.name]), undo: c.id) } } } label: { MenuItem(t("project.remove"), .close) }
          }
        }
      }
      if work { AddRow(t("project.contactAdd")) { nav.sheet = .contact(project: project.id, nil) } }
    }
  }
  /// Nur Ziffern und Plus: Eine Telefonnummer von drüben darf keine andere Adresse öffnen
  private func call(_ scheme: String, _ to: String) {
    let safe = scheme == "tel" ? to.filter { $0.isNumber || $0 == "+" } : to.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "@.-_+"))) ?? ""
    if let u = URL(string: "\(scheme):\(safe)") { openURL(u) }
  }
}

private struct MeetingsArea: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let _ = store.finds
    let list = store.client.meetings(project: project.id)
    if list.isEmpty { Blank(t("project.meetingsEmpty"), t("app.meetingsEmptyText")) } else {
      TableList {
        ForEach(list, id: \.id) { m in
          Button { nav.open(.meeting(m.id, project: project.id)) } label: {
            HStack(spacing: 12) {
              Icon(m.videos.isEmpty ? .meetings : .video, 20)
              VStack(alignment: .leading, spacing: 2) { Text(m.name).font(.body.weight(.medium)).lines(2); Text(meetingLine(m)).font(.subheadline).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: .infinity, alignment: .leading)
              Text(Wording.ago(m.at)).font(.subheadline).foregroundStyle(Color.ink2).fixedSize()
            }
            .padding(.vertical, 11).contentShape(.rect).accessibilityElement(children: .combine)
          }
          .buttonStyle(RowStyle()).pulls(.meeting(m)).plain()
          .contextMenu {
            if store.rights(m.id).work { Button { nav.sheet = .give(.meeting(m)) } label: { MenuItem(t("project.giveAgentMenu"), .give) } }
          }
        }
      }
    }
  }
}
@MainActor func meetingLine(_ m: Meeting) -> String {
  [Wording.length(m.durationS), m.audio.isEmpty ? t("project.noSound") : nil, m.videos.isEmpty ? nil : t("project.videos", ["n": m.videos.count]), m.shots.isEmpty ? nil : t("project.screenshots", ["n": m.shots.count]), m.hasText ? t("project.withTranscript") : nil].compactMap { $0 }.joined(separator: ", ")
}

struct SearchField: View {
  @Binding var text: String
  let hint: String
  @FocusState private var focused: Bool
  var body: some View {
    HStack(spacing: 9) {
      Icon(.search, 17).foregroundStyle(Color.ink2)
      TextField(text: $text, prompt: Text(hint).foregroundStyle(Color.ink2)) { Text(hint) }.focused($focused).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
      if !text.isEmpty { Button { text = "" } label: { Icon(.close, 15).foregroundStyle(Color.ink2).frame(width: 30, height: 30).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(t("app.clear")) }
    }
    .field(focused: focused)
  }
}
