import SwiftUI
import WerkbankKern
import WerkbankTerminal

/// Eine Sitzung: Verlauf zum Lesen, Terminal zum Bedienen, unten das Schreibfeld
struct SessionScreen: View {
  let id: String
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(Settings.self) private var settings
  @Environment(\.inPane) private var pane
  @Environment(\.low) private var low
  @Environment(\.scenePhase) private var phase
  @Environment(AppModel.self) private var app
  /// Liegt bei den Tabs: Die Ansicht selbst entsteht neu, wenn der Tab wechselt oder in die andere Hälfte wandert
  private var face: Face? { get { nav.faces[id] } nonmutating set { nav.faces[id] = newValue } }
  /// Das Terminal von eben. Ist der PC weg, nennt der Stand keines mehr, eine Meldung dazu soll aber stehen bleiben.
  @State private var last: String?
  @State private var eye = UUID()

  var body: some View {
    if let s = store.session(id) { screen(s) } else {
      Page { HeadTitle(t("common.session")) } trail: {} content: { NotShown(id: id, title: "ios.sessionNotShown") }
    }
  }
  private func shown(_ s: Session) -> Face { store.pty(s) == nil ? .history : face ?? first(s) }
  /// Womit sie aufgeht. Danach wechselt nur noch der Mensch: Sonst spränge die Ansicht weg, sobald man mit 1 geantwortet hat, oder mitten im Schreiben.
  private func first(_ s: Session) -> Face { s.wantsKeys && store.woken[s.id] == nil && !store.sending.contains(s.id) ? .terminal : .history }

  private func screen(_ s: Session) -> some View {
    let p = store.project(s.projectId), now = shown(s), spot = nav.spots[s.id], h = store.history(s.id, spot), term = store.pty(s), actions = SessionActions(session: s, store: store, nav: nav)
    return VStack(spacing: 0) {
      Page {
        HStack(spacing: 11) {
          Button { nav.open(.project(s.projectId, .agents)) } label: { ProjectMark(project: p, size: 32).frame(minWidth: 40, minHeight: 44).contentShape(.rect) }
            .buttonStyle(RowStyle()).accessibilityLabel(t("session.openProject", ["name": p?.name ?? ""]))
          VStack(alignment: .leading, spacing: 1) {
            Text(s.title).font(.engraved(17, .headline)).lineLimit(2).minimumScaleFactor(0.85)
            SessionStateLine(session: s)
          }
          .accessibilityElement(children: .ignore).accessibilityLabel(Wording.spoken(s, project: p?.name)).accessibilityAddTraits(.isHeader)
        }
      } trail: {
        Menu { actions.menu(inSession: true) } label: { Icon(.dots, 20).frame(width: 44, height: 44).contentShape(.rect) }.accessibilityLabel(t("session.more"))
      } content: {
        VStack(spacing: 0) {
          if term != nil, !low { Faces(face: Binding { now } set: { face = $0 }) }
          let at = term ?? last
          // Die Hinweise warten, bis die Tastatur zu ist. Bricht die Leitung ab, geht sie von selbst zu.
          if !low { ForEach(store.strays(s.id, besides: at), id: \.self) { LostNote(pty: $0, session: s.id, project: s.projectId, old: true) } }
          if let at, !low { LostNote(pty: at, session: s.id, project: s.projectId, waits: s.wantsKeys ? s.state : nil, old: at != term).id(at) }
          ZStack {
            // Der Verlauf bleibt darunter stehen, damit er beim Zurückwechseln nicht springt
            HistoryView(session: s, visible: now == .history, h: h, spot: spot).id(spot?.id).environment(\.openURL, OpenURLAction { nav.tunnel($0, project: s.projectId) ? .handled : .systemAction }).opacity(now == .history ? 1 : 0).accessibilityHidden(now != .history)
            if now == .terminal, let term { TerminalPane(console: store.console(term), session: s).id(term) }
          }
          if now == .history, !low, s.state == .starting, term != nil { StartingNote(since: s.live?.startedAt) { face = .terminal } }
          if now == .history, !low, term != nil, s.state == .waitingPermission || s.state == .waitingDialog, store.rights(s.id).work { AskNote(session: s) { face = .terminal } }
          // Am Terminal nimmt die offene Tastatur schon den halben Schirm
          if !low, spot == nil || now == .terminal, now == .history || !ScreenKeyboard.shared.up { LimitNote(session: s) }
          if now == .history { if let spot { SpotBar(gone: h.gone(spot)) { nav.spots[s.id] = nil } } else { Composer(session: s, pty: term) } }
        }
      }
    }
    .onChange(of: now, initial: true) { report(s, now) }
    .onChange(of: phase) { report(s, now) }
    .onChange(of: app.lock.locked) { report(s, now) }
    .onChange(of: s.attention) { report(s, now) }
    .onChange(of: term, initial: true) { _, on in if let on { last = on; if face == nil { face = first(s) } } }
    // Ist nur der PC weg, geht es danach dort weiter, wo man war
    .onChange(of: s.ptyId) { old, new in if new == nil, old != nil, p?.offline != true { face = nil; last = nil } }
    .onDisappear { store.sees(eye) }
  }
  /// Wer hinsieht, hat es gesehen: Der PC nimmt „Braucht dich“ dann auch dort weg
  private func report(_ s: Session, _ f: Face) { store.sees(eye, ptys: f == .terminal ? [store.pty(s)].compactMap { $0 } : [], session: phase == .active && !app.lock.locked ? s.id : "") }
}

/// Wo sonst das Schreibfeld ist: Was man hier liest, ist nicht das Ende
private struct SpotBar: View {
  let gone: Bool, back: () -> Void
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    layout {
      Text(t(gone ? "session.spotGone" : "session.spot")).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      Button(action: back) { IconLabel(t("session.spotEnd"), .bottom) }.buttonStyle(.plate(.main)).layoutPriority(1)
    }
    .bar().foregroundStyle(Color.ink).padding(.horizontal, 14).padding(.vertical, 9).frame(maxWidth: 744).frame(maxWidth: .infinity)
    .background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) }
    .onChange(of: gone, initial: true) { _, on in if on { AccessibilityNotification.Announcement(t("session.spotGone")).post() } }
  }
}

/// Die Sitzung steht am Limit des Kontos. Kein Gelb: Es geht vorbei, auch ohne dass jemand etwas tut.
private struct LimitNote: View {
  let session: Session
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  /// Was gerade zum PC unterwegs ist
  @State private var wish: Bool?
  var body: some View {
    if let l = session.limit {
      let a = SessionActions(session: session, store: store, nav: nav)
      Group {
        if a.rights.plan {
          // Quer am Handy zählt jede Zeile, die dem Terminal bleibt
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { said(l).fixedSize(); go(l, a) }.padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 0) { said(l).padding(.top, 10); go(l, a, inset: type.isAccessibilitySize ? 0 : 27) }
          }
        } else { said(l).padding(.vertical, 10) }
      }
      .fixedSize(horizontal: false, vertical: true).bar().foregroundStyle(Color.ink).padding(.horizontal, 14).frame(maxWidth: 744, alignment: .leading).frame(maxWidth: .infinity).background(Color.tisch3)
      .onChange(of: l.again) { wish = nil }
    }
  }
  private func said(_ l: SessionLimit) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Icon(.plans, 17).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
      Text("\(Text(t(l.kind == .fiveHours ? "plan.limitFive" : "plan.limitSeven")).fontWeight(.semibold)) \(l.resets > Date.now.ms ? t("plan.limitUntil", ["when": Wording.near(l.resets)]) : t("plan.limitOver"))").font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
  private func go(_ l: SessionLimit, _ a: SessionActions, inset: CGFloat = 0) -> some View {
    Toggle(isOn: Binding { wish ?? (l.again != nil) } set: { v in wish = v; Task { if await a.goOn(v) { try? await Task.sleep(for: .seconds(3)) }; wish = nil } }) {
      Text(l.again.map { t("plan.goesOn", ["when": Wording.near($0)]) } ?? t("plan.goOnOffer")).font(.subheadline).padding(.leading, inset)
    }
    .toggleStyle(WideToggle()).disabled(wish != nil)
  }
}

/// Claude fragt etwas, während man den Verlauf liest: Beantwortet wird es im Terminal
private struct AskNote: View {
  let session: Session
  let look: () -> Void
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let s = Wording.state(session), layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    layout {
      Text(s.prefix(1).uppercased() + s.dropFirst()).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      Button(t("app.toTerminal"), action: look).buttonStyle(.plate(.onSchild))
    }
    .foregroundStyle(Color.schildInk).padding(.horizontal, 14).padding(.vertical, 9).background(Color.schild)
  }
}

/// Getipptes, das nicht ankam. Steht über dem Terminal, bis jemand entscheidet: Es könnte ein Befehl sein, den man inzwischen nicht mehr will, darum schickt die App nichts von selbst.
struct LostNote: View {
  let pty: String, session: String?, project: String
  /// Ist inzwischen eine Frage offen, wäre ein Enter darin die Antwort. Einzeln Getipptes prüft der PC nicht noch einmal, darum bleibt der Knopf so lange weg.
  var waits: SessionState?
  /// Dieses Terminal gibt es am PC nicht mehr. Ansehen lässt sich der Text, noch einmal dorthin schicken nicht.
  var old = false
  @Environment(Store.self) private var store
  @State private var open = false
  var body: some View {
    let all = store.unsent[pty] ?? [], back = store.project(project).flatMap({ store.peer($0.peer) })?.status == .connected, what = all.contains { $0.chars() > 0 }
    VStack(spacing: 0) {
      if !all.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          HStack(alignment: .top, spacing: 6) {
            Text(Self.text(all, back: back)).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 11)
            IconButton(.close, t("common.closeMessage"), size: 16) { store.drop(unsent: pty) }
          }
          // Ohne Leitung ginge es gleich wieder verloren: Der Knopf kommt mit ihr zurück
          let again = back && !old && all.allSatisfy { $0.canSendAgain() }
          if again, let waits { Text(t(waits == .starting ? "app.sendAfterStart" : "app.sendAfter")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }
          // Es kann ein Passwort sein: Zu lesen ist es erst auf Wunsch
          if open, what { ScrollView { Text(all.map { $0.text().trimmingCharacters(in: .newlines) }.joined(separator: "\n")).font(.mono(14, .subheadline)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 120).fixedSize(horizontal: false, vertical: true).scrollBounceBehavior(.basedOnSize).padding(.trailing, 10) }
          if again && waits == nil || what {
            FlowRow {
              if again, waits == nil { Button(t("app.sendAgain")) { store.sendAgain(pty) }.buttonStyle(.plate) }
              if what { Button(t(open ? "ios.unsentHide" : "ios.unsentShow")) { open.toggle() }.buttonStyle(.plate) }
            }
          }
        }
        .bar().foregroundStyle(Color.ink).padding(.leading, 14).padding(.trailing, 4).padding(.bottom, 10).background(Color.tisch3)
      }
    }
    .onAppear { store.watched[session ?? pty, default: 0] += 1; if let session { store.homes[pty] = session } }.onDisappear { store.watched[session ?? pty, default: 1] -= 1 }
  }
  /// Riss es dabei ab, kam es vielleicht noch an, und der Satz rät nachzusehen. Sonst steht davor, dass es nicht hinausging.
  /// Ist der PC wieder da, stimmt „nicht erreichbar“ nicht mehr, und es bleibt nur, dass es nicht hinausging.
  static func text(_ all: [Unsent], back: Bool = false) -> String {
    if let maybe = all.first(where: { $0.maybeArrived() }) { return sentence(maybe.why()) }
    return [t("app.unsent"), all.last.flatMap { back && $0.why().key == "remote.errOffline" ? nil : sentence($0.why()) }].compactMap { $0 }.joined(separator: " ")
  }
}

/// Startet sie länger, will Claude vielleicht etwas wissen, etwa ob es dem Ordner trauen darf. Das beantwortet nur ein Mensch, und zwar im Terminal.
private struct StartingNote: View {
  let since: Int64?
  let look: () -> Void
  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { c in
      if let since, c.date.timeIntervalSince(Wording.date(since)) > 6 {
        HStack(spacing: 12) {
          Text(t("app.startingSlow")).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
          Button(t("app.toTerminal"), action: look).buttonStyle(.plate)
        }
        .foregroundStyle(Color.ink).padding(.horizontal, 14).padding(.vertical, 9).background(Color.tisch3)
      }
    }
  }
}

/// Zeichen, Zustand und PC unter dem Titel
struct SessionStateLine: View {
  let session: Session
  @Environment(Store.self) private var store
  @Environment(\.onLacquer) private var lack
  var body: some View {
    let p = store.project(session.projectId)
    HStack(spacing: 6) {
      AgentSign(look: session.look, size: 14, onLack: lack)
      Text([Wording.state(session), store.peers.count > 1 ? p.flatMap { store.peer($0.peer)?.name } : nil].compactMap { $0 }.joined(separator: ", ")).font(.footnote).lines(2)
    }
    .foregroundStyle(lack ? Color.lackInk2 : .ink2)
  }
}

/// Zwei Karteireiter: Verlauf und Terminal
private struct Faces: View {
  @Binding var face: Face
  @Environment(\.inPane) private var pane
  var body: some View {
    HStack(alignment: .bottom, spacing: 4) {
      tab(.history, t("session.history"), .doc); tab(.terminal, t("app.terminal"), .terminal)
    }
    .bar().padding(.horizontal, 12).padding(.top, pane ? 6 : 0).background { if pane { Color.tisch3 } else { Lacquer() } }
  }
  private func tab(_ f: Face, _ name: String, _ g: Glyph) -> some View {
    let on = f == face, dark = f == .terminal
    return Button { face = f } label: {
      HStack(spacing: 8) { Icon(g, 16); Text(name).font(.subheadline.weight(on ? .semibold : .regular)) }
        .foregroundStyle(on ? (dark ? Color.glasInk : .ink) : pane ? .ink2 : .lackInk2).frame(maxWidth: .infinity, minHeight: 42)
        .background { if on { UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(dark ? Color.glas : .tisch) } }.contentShape(.rect)
    }
    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
  }
}

/// Das Terminal samt allem, was die App dafür tut: verbinden, solange es zu sehen ist, Links prüfen, Bilder hochladen
struct TerminalPane: View {
  let console: Console
  var session: Session?
  var project: String?
  /// Schließt die Ansicht, wenn es am PC nichts mehr zu zeigen gibt. Bei einer Sitzung bleibt ja ihr Verlauf.
  var over: (() -> Void)?
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(Settings.self) private var settings
  @Environment(AppModel.self) private var app
  @Environment(\.openURL) private var openURL
  @State private var uploads = UploadModel()
  var body: some View {
    let id = session?.id ?? console.pty, rights = store.rights(id), ended = console.model.exitCode != nil, works = rights.work && !console.away && !ended
    VStack(spacing: 0) {
      if !rights.work, let why = store.why(rights, session?.projectId ?? project) { Note(why, .eye).padding(8).background(Color.glas) }
      // Sonst sähe es aus wie eben noch, und Getipptes verschwände
      else if console.away { OverNote(text: t("remote.errRefused"), close: over) }
      // Eine Sitzung zeigt gleich von selbst wieder ihren Verlauf
      else if ended, session == nil { OverNote(text: t("ios.shellEnded"), close: over) }
      TerminalScreen(model: console.model)
      UploadStrip(model: uploads)
    }
    .background(Color.glas)
    .onAppear {
      let m = console.model
      m.canWork = works; m.fontSize = settings.termFont; m.speaksOutput = settings.speakTerm; m.language = Texts.current.lang.rawValue
      m.awaitsApproval = session?.wantsKeys ?? false
      console.onLink = { link in if let u = URL(string: link), ["http", "https"].contains(u.scheme?.lowercased() ?? "") { open(u) } }
      console.onFont = { settings.termFont = $0 }
      console.onPaste = { ask in if nav.sheet == nil { nav.sheet = .paste(ask) } else { ask.answer(false) } }
      console.onAttach = { items in Task { await uploads.take(items, project: session?.projectId ?? project ?? "", store: store) { console.insert($0) } } }
      console.appear()
    }
    .onChange(of: works) { _, on in console.model.canWork = on }
    .onChange(of: session?.wantsKeys) { _, on in console.model.awaitsApproval = on ?? false }
    .onChange(of: app.lock.locked || app.lock.covered) { _, hidden in if !hidden { console.model.returned() } }
    .onDisappear { console.disappear() }
  }
  private func open(_ u: URL) { if !nav.tunnel(u, project: session?.projectId ?? project) { openURL(u) } }
}

/// Das Terminal steht noch da, dahinter ist aber nichts mehr
private struct OverNote: View {
  let text: String
  let close: (() -> Void)?
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    layout {
      Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      if let close { Button(t("common.close"), action: close).buttonStyle(.plate) }
    }
    .foregroundStyle(Color.ink).padding(.horizontal, 14).padding(.vertical, 9).background(Color.tisch3)
    .onAppear { AccessibilityNotification.Announcement(text).post() }
  }
}

/// Eine Eingabezeile am PC ohne Sitzung
struct ShellScreen: View {
  let pty: String, project: String
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  /// Ist das Projekt gerade nicht freigegeben, nennt es der Stand nicht mehr. Der Kopf sagt trotzdem, wovor man sitzt.
  @State private var known: Project?
  @Environment(\.low) private var low
  var body: some View {
    let p = store.project(project) ?? known, console = store.console(pty), gone = console.away || console.model.exitCode != nil
    Page {
      HStack(spacing: 11) { ProjectMark(project: p, size: 30); VStack(alignment: .leading, spacing: 1) { Text(p?.name ?? "").font(.engraved(17, .headline)).lineLimit(1); Text(t("app.shell")).font(.footnote) } }
    } trail: {
      if !gone, store.rights(project).work { IconButton(.close, t("app.shellClose")) { store.close(shell: pty, project: project, nav) } }
    } content: { VStack(spacing: 0) { if !low { LostNote(pty: pty, session: nil, project: project, old: gone) }; TerminalPane(console: console, session: nil, project: project) { store.leave(shell: pty, project: project, nav) } } }
    .onChange(of: store.project(project), initial: true) { _, new in if let new { known = new } }
  }
}
