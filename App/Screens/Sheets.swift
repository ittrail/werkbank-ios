import SwiftUI
import WerkbankKern

/// Alle Blätter und Rückfragen an einer Stelle
struct Sheets: ViewModifier {
  @Environment(Nav.self) private var nav
  func body(content: Content) -> some View {
    @Bindable var nav = nav
    content
      .sheet(item: $nav.sheet) { s in
        Group {
          switch s {
          case .newAgent(let p, let cwd): NewAgentSheet(project: p, cwd: cwd)
          case .newProject: NewProjectSheet()
          case .editProject(let id): EditProjectSheet(id: id)
          case .give(let g): GiveSheet(gift: g)
          case .move(let id): MoveSheet(id: id)
          case .link(let p, let l): LinkSheet(project: p, link: l)
          case .site(let p, let s): SiteSheet(project: p, site: s)
          case .contact(let p, let c): ContactSheet(project: p, contact: c)
          case .plan(let p, let x): PlanSheet(project: p, plan: x)
          case .pair: PairSheet()
          case .keys: KeysSheet()
          case .paste(let p): PasteSheet(ask: p)
          }
        }
        .overlay(alignment: .bottom) { NoticeBar() }.modifier(LowRoom())
      }
      .alert(nav.question?.title ?? "", isPresented: Binding { nav.question != nil } set: { if !$0 { nav.question = nil } }, presenting: nav.question) { q in
        Button(q.go, role: q.danger ? .destructive : nil) { q.run() }
        Button(q.keep, role: .cancel) {}
      } message: { Text($0.text) }
  }
}

/// Blatt mit Kopf, Inhalt und festem Knopf am Ende
struct SheetPage<Content: View>: View {
  let title: String
  var go: String?, ready = true, busy = false, run: () -> Void = {}
  /// Der andere Weg, gleich neben dem Hauptknopf, wo ihn der Daumen findet
  var other: (name: String, run: () -> Void)?
  /// Warum es so nicht geht, gleich über dem Knopf, den man eben gedrückt hat
  var trouble: String?
  @ViewBuilder var content: Content
  @Environment(\.dismiss) private var dismiss
  @Environment(\.low) private var low
  var body: some View {
    VStack(spacing: 0) {
      if low { LowBar(title) }
      else { HStack { Heading(title); Spacer(); IconButton(.close, t("common.close")) { dismiss() }.keyboardShortcut(.cancelAction) }.bar().padding(.leading, 20).padding(.trailing, 8).padding(.top, 12).padding(.bottom, 4) }
      ScrollView { VStack(alignment: .leading, spacing: 18) { content }.padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading) }.scrollDismissesKeyboard(.interactively).aboveKeys()
      if let go, !low {
        VStack(spacing: 10) {
          if let trouble { Note(trouble) }
          Button(action: run) { HStack(spacing: 10) { if busy { ProgressView() }; Text(go) } }.buttonStyle(.plate(.main, wide: true)).keyboardShortcut(.return, modifiers: .command).disabled(!ready || busy)
          if let other { Button(other.name, action: other.run).buttonStyle(.plate(wide: true)) }
        }
        .bar().padding(.horizontal, 20).padding(.vertical, 12).background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) }
      }
    }
    .foregroundStyle(Color.ink).background { Color.tisch.ignoresSafeArea() }
    // Am iPad schlösse schon ein Tipp neben das Formular es samt dem Getippten. Was man nur ansieht oder auswählt, geht weiter so zu
    .interactiveDismissDisabled(go != nil && UIDevice.current.userInterfaceIdiom == .pad)
  }
}
/// Beschriftung über einem Feld
struct Labelled<C: View>: View {
  let label: String
  var hint: String?
  @ViewBuilder var content: C
  init(_ label: String, hint: String? = nil, @ViewBuilder content: () -> C) { self.label = label; self.hint = hint; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
      content
      if let hint { Text(hint).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }
    }
  }
}
struct InputField: View {
  let label: String
  @Binding var text: String
  var mono = false, keyboard: UIKeyboardType = .default, prompt = ""
  @FocusState private var focused: Bool
  var body: some View {
    TextField(text: $text, prompt: Text(verbatim: prompt).foregroundStyle(Color.ink2), axis: .vertical) { Text(label) }.font(mono ? .mono(15, .body) : .body).focused($focused).keyboardType(keyboard).autocorrectionDisabled(mono || keyboard != .default).textInputAutocapitalization(mono || keyboard != .default ? .never : nil).field(focused: focused).accessibilityLabel(label)
  }
}
/// Projekt wählen, aus einem Menü mit Marken
struct ProjectChoice: View {
  @Binding var project: String?
  @Environment(Store.self) private var store
  var body: some View {
    Menu {
      ForEach(store.visible.filter { store.rights($0.id).work }.prefix(60), id: \.id) { p in Button { project = p.id } label: { Text(p.name); if let pc = pc(p) { Text(pc) } } }
    } label: {
      HStack(spacing: 11) {
        if let p = project.flatMap({ store.project($0) }) { ProjectMark(project: p, size: 28); VStack(alignment: .leading, spacing: 1) { Text(p.name).font(.body.weight(.medium)); if let pc = pc(p) { Text(pc).font(.footnote).foregroundStyle(Color.ink2) } }.multilineTextAlignment(.leading) } else { Text(t("app.pickProject")).foregroundStyle(Color.ink2) }
        Spacer(); Icon(.down, 14).foregroundStyle(Color.ink2)
      }
      .foregroundStyle(Color.ink).field()
    }
  }
  /// Erst bei mehreren PCs ist es eine Frage, auf welchem er startet
  private func pc(_ p: Project) -> String? { store.peers.count > 1 ? store.peer(p.peer)?.name.nonEmpty : nil }
}

private struct NewAgentSheet: View {
  @State var project: String?
  @State var cwd: String?
  @State private var dirs: [String] = []
  @State private var prompt = ""
  @State private var busy = false
  @State private var picking = false
  @FocusState private var focused: Bool
  @Environment(\.low) private var low
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let p = project.flatMap { store.project($0) }, r = project.map { store.rights($0) }
    SheetPage(title: t("dialogs.newAgent"), go: t("dialogs.start"), ready: p != nil && r?.work == true, busy: busy, run: start) {
      Labelled(t("common.project")) { ProjectChoice(project: $project) }
      if let r, !r.work, let why = store.why(r, project) { Note(why) }
      Labelled(t("dialogs.firstTask"), hint: t("dialogs.firstTaskHint")) {
        TextField("", text: $prompt, axis: .vertical).lineLimit(low ? 1...3 : 4...10).focused($focused).field(focused: focused).accessibilityLabel(t("dialogs.firstTask"))
      }
      if let p {
        Labelled(t("dialogs.agentFolder")) {
          VStack(spacing: 0) {
            ForEach(dirs.isEmpty ? [cwd ?? p.root] : dirs, id: \.self) { d in
              let on = d == (cwd ?? p.root)
              Button { cwd = d } label: { HStack(spacing: 11) { Radio(on: on); Text(d).font(.mono(14, .subheadline)).multilineTextAlignment(.leading); Spacer(minLength: 0) }.padding(.vertical, 9).frame(minHeight: 44).contentShape(.rect) }.buttonStyle(RowStyle()).accessibilityAddTraits(on ? .isSelected : [])
            }
            Button(t("dialogs.otherFolder")) { picking = true }.buttonStyle(.plate).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
          }
        }
      }
    }
    .task(id: project) {
      guard let project else { return }
      if prompt.isEmpty, let d = store.drafts.removeValue(forKey: "neu:" + project) { prompt = d }
      let l = (try? await store.client.cwds(project: project)) ?? []
      var out = l; if let cwd, !out.contains(cwd) { out.insert(cwd, at: 0) }; dirs = Array(out.prefix(8))
    }
    .onChange(of: project) { cwd = nil; dirs = [] }
    .sheet(isPresented: $picking) { FolderSheet(project: project, peer: nil, start: cwd ?? p?.root ?? "") { d in cwd = d; if !dirs.contains(d) { dirs.insert(d, at: 0) } }.modifier(LowRoom()) }
  }
  private func start() {
    guard let project, let p = store.project(project) else { return }
    busy = true; let size = Console.lastSize
    Task {
      do { let n = try await store.client.newSession(project: project, cwd: cwd ?? p.root, prompt: prompt, cols: size.cols, rows: size.rows); dismiss(); nav.open(.session(n.sessionId)) } catch { store.fail(error) }
      busy = false
    }
  }
}
struct Radio: View { let on: Bool; var body: some View { Circle().strokeBorder(on ? Color.gruen : .linie2, lineWidth: on ? 6 : 1.5).frame(width: 20, height: 20).accessibilityHidden(true) } }

/// Ordner auf dem PC durchblättern
private struct FolderSheet: View {
  let project: String?, peer: String?, start: String, done: (String) -> Void
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var now: Folders?
  @State private var error: String?
  @State private var busy = false
  var body: some View {
    let name = project.flatMap { store.rights($0).pc.nonEmpty } ?? peer.flatMap { store.peer($0)?.name } ?? ""
    SheetPage(title: t("remote.folderList", ["name": name]), go: t("app.takeFolder"), ready: now?.dir.isEmpty == false, run: { if let d = now?.dir { done(d); dismiss() } }) {
      VStack(alignment: .leading, spacing: 0) {
        if let now {
          Text(now.dir.nonEmpty ?? t("remote.folderDrives")).font(.mono(14, .subheadline)).padding(.bottom, 8)
          if !now.dir.isEmpty { row(t("remote.folderUp"), .up) { go(now.parent) } }
          ForEach(now.dirs, id: \.self) { d in row(d, .folder) { go(now.dir.isEmpty ? d : now.dir + (now.dir.hasSuffix("\\") || now.dir.hasSuffix("/") ? "" : now.dir.contains("/") ? "/" : "\\") + d) } }
          if now.dirs.isEmpty { Text(t(project == nil ? "remote.folderNone" : "remote.folderLast")).foregroundStyle(Color.ink2).padding(.vertical, 12) }
        } else if busy { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
        if let error { Note(error) }
      }
    }
    .task { go(start) }
  }
  private func row(_ s: String, _ g: Glyph, _ run: @escaping () -> Void) -> some View { Button(action: run) { HStack(spacing: 12) { Icon(g, 18); Text(s).multilineTextAlignment(.leading); Spacer(minLength: 0) }.frame(minHeight: 46).contentShape(.rect) }.buttonStyle(RowStyle()) }
  private func go(_ d: String) { busy = true; error = nil; Task { do { now = try await store.client.folders(project: project, peer: peer, dir: d) } catch { self.error = sentence(loading: error) }; busy = false } }
}

private struct NewProjectSheet: View {
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dismiss) private var dismiss
  @State private var peer: String?
  @State private var dir = ""
  @State private var name = ""
  @State private var busy = false
  @State private var picking = false
  var body: some View {
    let peers = store.peers.filter { $0.status == .connected && $0.granted?.level == .work && $0.granted?.projects == .all }
    SheetPage(title: t("dialogs.newProject"), go: t("dialogs.create"), ready: !dir.isEmpty && !name.trimmingCharacters(in: .whitespaces).isEmpty, busy: busy, run: create) {
      if peers.count > 1 { Labelled(t("remote.whichPc")) { Segments(label: t("remote.whichPc"), options: peers.map { (Optional($0.id), $0.name) }, value: $peer) } }
      Labelled(t("dialogs.folder")) { Button { picking = true } label: { HStack { Text(dir.nonEmpty ?? t("dialogs.noFolder")).font(dir.isEmpty ? .body : .mono(14, .body)).foregroundStyle(dir.isEmpty ? Color.ink2 : .ink).multilineTextAlignment(.leading); Spacer(); Icon(.folder, 18) }.field() }.buttonStyle(RowStyle()) }
      Labelled(t("dialogs.name")) { InputField(label: t("dialogs.name"), text: $name) }
      Text(t("dialogs.projectsAppear")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .onAppear { peer = peer ?? peers.first?.id }
    .sheet(isPresented: $picking) { FolderSheet(project: nil, peer: peer, start: dir) { d in dir = d; if name.isEmpty { name = d.split(whereSeparator: { "\\/".contains($0) }).last.map(String.init) ?? "" } }.modifier(LowRoom()) }
  }
  private func create() { guard let peer else { return }; busy = true; Task { do { let id = try await store.client.createProject(peer: peer, name: name, root: dir); dismiss(); nav.open(.project(id, .agents)) } catch { store.fail(error) }; busy = false } }
}

private struct EditProjectSheet: View {
  let id: String
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var hue: UInt8 = 0
  var body: some View {
    let p = store.project(id), work = store.rights(id).work, pc = p.flatMap { store.peer($0.peer)?.name } ?? ""
    SheetPage(title: t("dialogs.editProject"), go: t("common.save"), ready: !name.trimmingCharacters(in: .whitespaces).isEmpty, run: { save(p, work) }) {
      if let p { HStack(spacing: 14) { Mark(hue: Int(hue), mark: p.mark, size: 56, dot: store.dot(p)); Text(name).font(.engraved(20, .title3)) }.accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(.isImage) }
      if work { Labelled(t("dialogs.name"), hint: t("dialogs.farName", ["name": pc])) { InputField(label: t("dialogs.name"), text: $name) } }
      Labelled(t("dialogs.markColour"), hint: t("app.colourHere")) {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 4)], spacing: 4) {
          ForEach(0..<12, id: \.self) { i in
            Button { hue = UInt8(i) } label: { Circle().fill(Color.enamel[i]).frame(width: 34, height: 34).overlay { if Int(hue) == i { Circle().strokeBorder(Color.ink, lineWidth: 2.5).padding(-5) } }.frame(width: 48, height: 48).contentShape(.rect) }
              .buttonStyle(.plain).accessibilityLabel(t(hueKeys[i])).accessibilityAddTraits(Int(hue) == i ? .isSelected : [])
          }
        }
      }
    }
    .onAppear { if let p { name = p.name; hue = p.hue } }
  }
  private func save(_ p: Project?, _ work: Bool) {
    guard let p else { return }
    let change = ProjectChange(name: work && name != p.name ? name : nil, hue: hue != p.hue ? hue : nil)
    Task { if await store.act({ try await $0.updateProject(project: p.id, change: change) }) { dismiss() } }
  }
}

/// Einem Agent geben: Der Hinweis landet in der Eingabe, abgeschickt wird erst, wenn du es tust
private struct GiveSheet: View {
  let gift: Gift
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var busy: String?
  var body: some View {
    let _ = store.sessions
    let home = gift.project, all = store.client.sessionsOf(project: home).filter { gift.reaches($0, store) }
    let others = store.board.needs + store.board.working + store.board.rest
    let near = match(all).prefix(8), far = match(others.filter { s in s.projectId != home && gift.reaches(s, store) }).prefix(8)
    SheetPage(title: t("dialogs.give")) {
      SearchField(text: $query, hint: t("dialogs.giveSearch"))
      Button { newAgent(home) } label: { HStack(spacing: 13) { ProjectMark(project: store.project(home), size: 32); IconLabel(t("project.newAgent"), .plus).font(.body.weight(.medium)); Spacer() }.frame(minHeight: 48).contentShape(.rect) }.buttonStyle(RowStyle())
      VStack(spacing: 0) { ForEach(near, id: \.id) { row($0) } }
      if !far.isEmpty { SectionTitle(t("dialogs.giveOthers")); VStack(spacing: 0) { ForEach(far, id: \.id) { row($0) } } }
      if near.isEmpty, far.isEmpty, !query.isEmpty { Text(t("dialogs.giveNone")).foregroundStyle(Color.ink2) }
      Text(t("dialogs.giveHint")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
    }
  }
  private func match(_ l: [Session]) -> [Session] { let q = query.trimmingCharacters(in: .whitespaces); return q.isEmpty ? l : l.filter { $0.title.localizedCaseInsensitiveContains(q) || (store.project($0.projectId)?.name.localizedCaseInsensitiveContains(q) ?? false) } }
  private func row(_ s: Session) -> some View { Button { give(s) } label: { HStack { SessionRow(session: s); if busy == s.id { ProgressView() } }.padding(.vertical, 8) }.buttonStyle(RowStyle()).disabled(busy != nil) }

  private func give(_ s: Session) {
    busy = s.id
    Task { do { try await store.give(gift, to: s); dismiss(); nav.open(.session(s.id)) } catch { store.fail(error) }; busy = nil }
  }
  private func newAgent(_ p: String) {
    busy = "neu"
    Task {
      do {
        let x: String = switch gift {
        case .asset(let a): a.path.isEmpty ? a.name : "\"\(a.path)\" "
        case .meeting(let m): t("session.giveMeetingText", ["file": "\"\(try await store.client.meetingProtocol(meeting: m.id))\""]) + " "
        case .text(let x, _): x + " "
        case .files(let l, let q): try await gift.files(l, to: q, store)
        }
        store.drafts["neu:" + p] = x; nav.sheet = .newAgent(project: p, cwd: nil)
      } catch { store.fail(error) }
      busy = nil
    }
  }
}

private struct MoveSheet: View {
  let id: String
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  var body: some View {
    let s = store.session(id), here = s.flatMap { store.project($0.projectId) }
    let list = store.visible.filter { $0.peer == here?.peer && $0.id != here?.id && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
    SheetPage(title: t("dialogs.move")) {
      Text(t("dialogs.moveText", ["title": s?.title ?? ""])).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
      SearchField(text: $query, hint: t("dialogs.moveSearch"))
      LazyVStack(spacing: 0) {
        ForEach(list, id: \.id) { p in
          Button { Task { [id] in if await store.act({ try await $0.moveSession(session: id, project: p.id) }) { dismiss() } } } label: { HStack(spacing: 13) { ProjectMark(project: p, size: 32); Text(p.name).font(.engraved(17, .headline)); Spacer() }.padding(.vertical, 8).frame(minHeight: 50).contentShape(.rect) }.buttonStyle(RowStyle())
        }
      }
    }
  }
}

private struct LinkSheet: View {
  let project: String, link: WebLink?
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var url = ""
  @State private var title = ""
  var body: some View {
    SheetPage(title: t(link == nil ? "dialogs.linkNew" : "dialogs.linkEdit"), go: t("common.save"), ready: !url.trimmingCharacters(in: .whitespaces).isEmpty, run: { let (u, n, p, i) = (url, title, project, link?.id); Task { if await store.act({ try await $0.saveLink(project: p, id: i, url: u, title: n) }) { dismiss() } } }) {
      Labelled(t("dialogs.address")) { InputField(label: t("dialogs.address"), text: $url, keyboard: .URL, prompt: "https://") }
      Labelled(t("dialogs.linkTitle")) { InputField(label: t("dialogs.linkTitle"), text: $title) }
    }
    .onAppear { url = link?.url ?? ""; title = link?.title ?? "" }
  }
}
private struct SiteSheet: View {
  let project: String, site: Site?
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var url = ""
  @State private var name = ""
  @State private var password = ""
  @State private var change = false
  @FocusState private var focused: Bool
  var body: some View {
    let pc = store.rights(project).pc
    SheetPage(title: t(site == nil ? "dialogs.siteNew" : "dialogs.siteEdit"), go: t("common.save"), ready: !url.trimmingCharacters(in: .whitespaces).isEmpty, run: save) {
      Labelled(t("dialogs.address")) { InputField(label: t("dialogs.address"), text: $url, keyboard: .URL, prompt: t("dialogs.siteExample")) }
      Labelled(t("dialogs.name")) { InputField(label: t("dialogs.name"), text: $name) }
      Labelled(t("dialogs.sitePassword"), hint: t("app.sitePasswordHint", ["name": pc])) {
        if site?.hasPassword == true { Segments(label: t("dialogs.sitePassword"), options: [(false, t("dialogs.sitePasswordKeep")), (true, t("app.sitePasswordNew"))], value: $change) }
        if site?.hasPassword != true || change { SecureField(t(site?.hasPassword == true ? "app.sitePasswordEmpty" : "dialogs.sitePasswordNone"), text: $password).textContentType(.oneTimeCode).focused($focused).field(focused: focused).accessibilityLabel(t("dialogs.sitePassword")) }
      }
    }
    .onAppear { url = site?.url ?? ""; name = site?.name ?? "" }
  }
  private func save() {
    // nil lässt das gespeicherte Passwort, wie es ist; leer entfernt es
    let pw: String? = site?.hasPassword == true ? (change ? password : nil) : password.nonEmpty, (u, n, p, i) = (url, name, project, site?.id)
    Task { if await store.act({ try await $0.saveSite(project: p, id: i, name: n, url: u, password: pw) }) { password = ""; dismiss() } }
  }
}
private struct ContactSheet: View {
  let project: String, contact: Contact?
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var role = ""
  @State private var company = ""
  @State private var email = ""
  @State private var phone = ""
  @State private var note = ""
  var body: some View {
    SheetPage(title: t(contact == nil ? "dialogs.contactNew" : "dialogs.contactEdit"), go: t("common.save"), ready: !name.trimmingCharacters(in: .whitespaces).isEmpty, run: {
      let c = Contact(id: contact?.id ?? "", projectId: project, name: name, role: role, company: company, email: email, phone: phone, note: note)
      Task { if await store.act({ try await $0.saveContact(contact: c) }) { dismiss() } }
    }) {
      Labelled(t("dialogs.name")) { InputField(label: t("dialogs.name"), text: $name) }
      Labelled(t("dialogs.role")) { InputField(label: t("dialogs.role"), text: $role) }
      Labelled(t("dialogs.company")) { InputField(label: t("dialogs.company"), text: $company) }
      Labelled(t("dialogs.email")) { InputField(label: t("dialogs.email"), text: $email, keyboard: .emailAddress) }
      Labelled(t("dialogs.phone")) { InputField(label: t("dialogs.phone"), text: $phone, keyboard: .phonePad) }
      Labelled(t("dialogs.note")) { InputField(label: t("dialogs.note"), text: $note) }
    }
    .onAppear { if let c = contact { name = c.name; role = c.role; company = c.company; email = c.email; phone = c.phone; note = c.note } }
  }
}

struct AssetPicker: View {
  let project: String, done: (Asset) -> Void
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    VStack(spacing: 0) {
      HStack { Heading(t("common.assets")); Spacer(); IconButton(.close, t("common.close")) { dismiss() }.keyboardShortcut(.cancelAction) }.bar().padding(.leading, 20).padding(.trailing, 8).padding(.top, 12)
      if let p = store.project(project) { AssetsArea(project: p) { done($0); dismiss() } }
    }
    .foregroundStyle(Color.ink).background { Color.tisch.ignoresSafeArea() }
  }
}
struct MeetingPicker: View {
  let project: String, done: (Meeting) -> Void
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let list = store.client.meetings(project: project)
    SheetPage(title: t("common.meetings")) {
      if list.isEmpty { Text(t("project.meetingsEmpty")).foregroundStyle(Color.ink2) }
      VStack(spacing: 0) { ForEach(list, id: \.id) { m in Button { done(m); dismiss() } label: { HStack(spacing: 12) { Icon(.meetings, 20); VStack(alignment: .leading, spacing: 2) { Text(m.name).font(.body.weight(.medium)); Text("\(Wording.ago(m.at)), \(meetingLine(m))").font(.subheadline).foregroundStyle(Color.ink2) }; Spacer(minLength: 0) }.multilineTextAlignment(.leading).padding(.vertical, 10).contentShape(.rect) }.buttonStyle(RowStyle()) } }
    }
  }
}
struct ContactPicker: View {
  let project: String, done: (Contact) -> Void
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    let list = store.client.contacts(project: project)
    SheetPage(title: t("common.contacts")) {
      if list.isEmpty { Text(t("project.contactsEmpty")).foregroundStyle(Color.ink2) }
      VStack(spacing: 0) { ForEach(list, id: \.id) { c in Button { done(c); dismiss() } label: { HStack(spacing: 12) { Icon(.contacts, 20); VStack(alignment: .leading, spacing: 2) { Text(c.name).font(.body.weight(.medium)); Text([c.role, c.company].compactMap(\.nonEmpty).joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.ink2) }; Spacer(minLength: 0) }.multilineTextAlignment(.leading).padding(.vertical, 10).contentShape(.rect) }.buttonStyle(RowStyle()) } }
    }
  }
}

/// Alle Tasten auf einen Blick
private struct KeysSheet: View {
  private var rows: [(String, [(String, String)])] {
    [(t("dialogs.keysJump"), [("⌘K", t("dialogs.keyPalette")), ("⇧⌘J", t("dialogs.keyNext")), ("⇧⌘H", t("dialogs.keyHome"))]),
     (t("dialogs.keysTabs"), [("⌃⇥", t("app.nextTab")), ("⌃⇧⇥", t("app.previousTab")), ("⌘1 – ⌘9", t("dialogs.keyTabNumber")), ("⇧⌘W", t("dialogs.keyCloseTab")), ("⇧⌘T", t("dialogs.keyReopenTab")), ("⇧⌘E", t("dialogs.keySplitTab")), ("⇧⌘B", t("dialogs.keySidebar"))]),
     (t("dialogs.keysWork"), [("⇧⌘N", t("dialogs.keyNewAgent")), ("⌘F", t("app.keyFind")), ("↩\u{FE0E}", t("app.keySend")), ("⇧↩\u{FE0E}", t("dialogs.keyNewLine"))])]
  }
  var body: some View {
    SheetPage(title: t("dialogs.keys")) {
      ForEach(rows, id: \.0) { head, list in
        VStack(alignment: .leading, spacing: 0) {
          SectionTitle(head).padding(.bottom, 4)
          ForEach(list, id: \.0) { k, s in HStack(alignment: .firstTextBaseline, spacing: 14) { Text(k).font(.body.weight(.semibold)).frame(minWidth: 92, alignment: .leading); Text(s).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }.padding(.vertical, 7).accessibilityElement(children: .combine) }
        }
      }
    }
  }
}

/// Führt eine Eingabezeile Eingefügtes sofort aus, steht hier vorher, was es ist. Vorgabe ist Abbrechen: Zurückholen lässt sich nichts mehr.
private struct PasteSheet: View {
  let ask: Pasting
  @State private var yes = false
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    SheetPage(title: t("app.pasteRunsTitle", ["n": ask.lines]), go: t("common.cancel"), run: { dismiss() }, other: (t("app.pasteRunsGo"), { yes = true; dismiss() })) {
      Text(t(ask.lines == 1 ? "app.pasteRunsOne" : ask.open ? "app.pasteRunsRest" : "app.pasteRunsAll")).fixedSize(horizontal: false, vertical: true)
      Text(verbatim: String(ask.text.prefix(600)).replacing("\r", with: "\n").trimmingCharacters(in: .newlines)).font(.mono(14, .body)).lineLimit(6).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tisch2, in: .rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.linie) }
    }
    .presentationDetents([.medium, .large])
    // Hier schreibt man nichts, also weicht auch nichts einer Tastatur
    .environment(\.low, false)
    // Erst wenn es zu ist, auch nach dem Wegwischen: Vorher nähme das Terminal die Tastatur nicht zurück
    .onDisappear { ask.answer(yes) }
  }
}
