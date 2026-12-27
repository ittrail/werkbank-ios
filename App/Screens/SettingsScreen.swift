import SwiftUI
import WerkbankKern

struct SettingsScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(Settings.self) private var settings
  @Environment(\.openURL) private var openURL
  @State private var name = ""
  @State private var cache: UInt64 = 0
  @State private var denied = false
  @FocusState private var naming: Bool
  var body: some View {
    @Bindable var settings = settings
    let lock = settings.lock ?? app.lock.active(store)
    Page(t("common.settings")) {} content: {
      ScrollView {
        VStack(alignment: .leading, spacing: 30) {
          Block(t("app.thisDevice")) {
            Labelled(t("remote.deviceName"), hint: t("app.deviceNameHint")) {
              TextField("", text: $name).focused($naming).submitLabel(.done).onSubmit(rename).field(focused: naming).accessibilityLabel(t("remote.deviceName"))
            }
          }
          Block(t("app.lookGroup")) {
            Labelled(t("dialogs.theme")) { Segments(label: t("dialogs.theme"), options: [(.auto, t("app.themeAuto")), (.day, t("dialogs.themeDay")), (.night, t("dialogs.themeNight"))], value: $settings.theme) }
            Labelled(t("dialogs.language")) { Segments(label: t("dialogs.language"), options: [(String?.none, t("app.themeAuto"))] + Lang.allCases.map { (Optional($0.rawValue), $0.name) }, value: $settings.language) }
          }
          Block(t("app.terminal")) {
            Labelled(t("dialogs.fontSize")) {
              HStack(spacing: 14) {
                Text("npm test").font(.mono(settings.termFont)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                Text(settings.termFont.formatted(.number.precision(.fractionLength(0)).locale(Texts.current.locale))).monospacedDigit().foregroundStyle(Color.ink2)
                HStack(spacing: 6) {
                  Button { settings.termFont = max(8, settings.termFont - 1) } label: { Icon(.minus, 16) }.buttonStyle(.plate).disabled(settings.termFont <= 8).accessibilityHidden(true)
                  Button { settings.termFont = min(24, settings.termFont + 1) } label: { Icon(.plus, 16) }.buttonStyle(.plate).disabled(settings.termFont >= 24).accessibilityHidden(true)
                }
              }
              .frame(minHeight: 44).accessibilityElement(children: .ignore).accessibilityLabel(t("dialogs.fontSize")).accessibilityValue(Int(settings.termFont).formatted())
              .accessibilityAdjustableAction { settings.termFont = min(24, max(8, settings.termFont + ($0 == .increment ? 1 : -1))) }
            }
            Toggle(isOn: $settings.speakTerm) { ToggleText(t("app.speakTerm"), t("app.speakTermHint")) }.toggleStyle(PlateToggle())
          }
          Block(t("app.notifyGroup")) {
            Toggle(isOn: Binding { settings.notify } set: { on in Task { if on, await !Background.ask() { denied = true; return }; denied = false; settings.notify = on; app.background.plan() } }) { ToggleText(t("app.notify"), t("app.notifyHint")) }.toggleStyle(PlateToggle())
            if denied { Note(t("app.notifyDenied")); Button(t("app.openSettings")) { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } }.buttonStyle(.plate) }
            if settings.notify { Toggle(isOn: $settings.notifyNames) { ToggleText(t("app.notifyNames"), t("app.notifyNamesHint")) }.toggleStyle(PlateToggle()) }
          }
          Block(t("app.lockGroup")) {
            if AppLock.possible {
              Toggle(isOn: Binding { lock } set: { on in if on { settings.lock = true } else { unlockForGood() } }) { ToggleText(t("app.lock", ["method": AppLock.method]), t("app.lockHint")) }.toggleStyle(PlateToggle())
              if lock { Labelled(t("app.lockAfter")) { Segments(label: t("app.lockAfter"), options: Settings.lockSteps.map { ($0, lockStep($0)) }, value: $settings.lockAfter) } }
            } else { Note(t("app.lockImpossible"), .lock) }
            Text(t("app.lost")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
          }
          Block(t("app.dataGroup")) {
            Toggle(isOn: $settings.saveData) { ToggleText(t("app.saveData"), t("app.saveDataHint")) }.toggleStyle(PlateToggle())
            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 2) { Text(t("app.cache")); Text(t("app.cacheSize", ["size": Wording.bytes(cache)])).font(.footnote).foregroundStyle(Color.ink2) }.frame(maxWidth: .infinity, alignment: .leading)
              Button(t("app.cacheClear")) { store.client.clearCache(); cache = store.client.cacheSize() }.buttonStyle(.plate).disabled(cache == 0)
            }
          }
          Button { nav.open(.usage) } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text(t("usage.title")); Text(t("usage.settingsHint")).font(.footnote).foregroundStyle(Color.ink2) }; Spacer(); Icon(.chevron, 15).foregroundStyle(Color.ink2) }.frame(minHeight: 44).contentShape(.rect) }.buttonStyle(RowStyle())
          let hidden = store.projects.filter(\.hidden)
          if !hidden.isEmpty {
            Block(t("dialogs.hiddenProjects")) {
              ForEach(hidden, id: \.id) { p in HStack(spacing: 12) { ProjectMark(project: p, size: 30); Text(p.name).font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading); Button(t("dialogs.unhide")) { store.run { try await $0.updateProject(project: p.id, change: ProjectChange(hidden: false)) } }.buttonStyle(.plate) } }
            }
          }
          Block(t("app.aboutGroup")) {
            HStack { Text(t("app.version")); Spacer(); Text(AppModel.Folders.version).foregroundStyle(Color.ink2).monospacedDigit() }.accessibilityElement(children: .combine)
            Button { nav.open(.licences) } label: { HStack { Text(t("app.licences")); Spacer(); Icon(.chevron, 15).foregroundStyle(Color.ink2) }.frame(minHeight: 44).contentShape(.rect) }.buttonStyle(RowStyle())
            ForEach(Support.allCases, id: \.self) { s in SupportLink(to: s) { HStack { Text(s.title); Spacer(); Icon(.chevron, 15).foregroundStyle(Color.ink2) }.frame(minHeight: 44).contentShape(.rect) } }
            if store.demo { Button(t("app.demoLeave")) { app.leaveDemo() }.buttonStyle(.plate) }
            else { VStack(alignment: .leading, spacing: 8) { Button(t("app.demoOpen")) { app.openDemo("voll") }.buttonStyle(.plate); Text(t("app.demoOpenHint")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) } }
          }
        }
        .frame(maxWidth: 560, alignment: .leading).padding(18).frame(maxWidth: .infinity, alignment: nav.wide ? .leading : .center)
      }
      .scrollDismissesKeyboard(.interactively)
    }
    .foregroundStyle(Color.ink)
    .onAppear { name = store.device.name; cache = store.client.cacheSize() }
    .onChange(of: naming) { _, on in if !on { rename() } }
  }
  private func rename() { let n = name.trimmingCharacters(in: .whitespaces); guard n != store.device.name else { return }; do { try store.client.setDeviceName(name: n) } catch { store.fail(error); name = store.device.name } }
  private func lockStep(_ s: Int) -> String { s == 0 ? t("app.lockNow") : s < 3600 ? t("app.lockMinutes", ["n": s / 60]) : t("app.lockHours", ["n": s / 3600]) }
  private func unlockForGood() { nav.question = Question(title: t("app.lockOffTitle"), text: t("app.lockOffText"), go: t("app.lockOffGo"), keep: t("app.lockKeep")) { [settings] in settings.lock = false } }
}
private struct Block<C: View>: View {
  let title: String
  @ViewBuilder var content: C
  init(_ t: String, @ViewBuilder content: () -> C) { title = t; self.content = content() }
  var body: some View { VStack(alignment: .leading, spacing: 16) { SectionTitle(title); content }.frame(maxWidth: .infinity, alignment: .leading) }
}
private struct ToggleText: View {
  let title: String, hint: String
  init(_ t: String, _ h: String) { title = t; hint = h }
  var body: some View { VStack(alignment: .leading, spacing: 3) { Text(title); Text(hint).font(.footnote).foregroundStyle(Color.ink2) }.fixedSize(horizontal: false, vertical: true) }
}

/// Lizenzen von allem, was mitgeliefert wird. Die Texte liegen als Dateien bei, damit sie immer zum Inhalt passen.
struct LicencesScreen: View {
  struct Entry: Identifiable, Sendable { let name: String, licence: String, url: URL; var id: String { name } }
  @State private var open: String?
  @State private var fonts: [Entry] = []
  @State private var crates: [Entry] = []
  var body: some View {
    Page(t("app.licences")) {} content: {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          Text(t("app.licencesIntro")).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).padding(.bottom, 10)
          ForEach(fonts + crates) { row($0) }
        }
        .frame(maxWidth: 640, alignment: .leading).padding(18).frame(maxWidth: .infinity)
      }
    }
    .foregroundStyle(Color.ink)
    .task { (fonts, crates) = await Task.detached { (Self.readFonts(), Self.readCrates()) }.value }
  }
  @ViewBuilder private func row(_ e: Entry) -> some View {
    let on = open == e.name
    Button { open = on ? nil : e.name } label: {
      HStack(spacing: 10) { Icon(on ? .down : .chevron, 14); Text(e.name).font(.body.weight(.medium)); Spacer(minLength: 12); Text(e.licence).font(.subheadline).foregroundStyle(Color.ink2).multilineTextAlignment(.trailing) }.frame(minHeight: 46).contentShape(.rect)
    }
    .buttonStyle(RowStyle()).accessibilityAddTraits(on ? .isSelected : [])
    if on, let s = try? String(contentsOf: e.url, encoding: .utf8) { DocumentText(text: s) }
  }
  /// Ein Lizenztext kann Hunderte Zeilen haben: in Stücken, damit das Aufklappen nicht stockt
  private struct DocumentText: View {
    let text: String
    var body: some View {
      ForEach(Markup.plain(text)) { p in if case .text(let s) = p.kind { Text(s).font(.footnote).foregroundStyle(Color.ink2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.leading, 24) } }
      Color.clear.frame(height: 14)
    }
  }
  nonisolated static func readFonts() -> [Entry] {
    let own = Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: nil) ?? []
    // Der Terminalbaustein ist ein eigenes Paket und bringt seine Texte in seinem Bündel mit
    let term = Bundle.main.url(forResource: "WerkbankTerminal_WerkbankTerminal", withExtension: "bundle").flatMap { Bundle(url: $0) }?.urls(forResourcesWithExtension: "txt", subdirectory: "Lizenzen") ?? []
    let names = ["CascadiaMono-OFL.txt": "Cascadia Mono", "NotoSansSymbols-OFL.txt": "Noto Sans Symbols", "xterm.js-LICENSE.txt": "xterm.js"]
    return Dictionary((own + term).filter { $0.lastPathComponent.contains("-OFL") || names[$0.lastPathComponent] != nil }.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { a, _ in a })
      .map { f, u in Entry(name: names[f] ?? f.replacing("-OFL.txt", with: ""), licence: f.contains("-OFL") ? "OFL-1.1" : "MIT", url: u) }.sorted { $0.name < $1.name }
  }
  /// Die Rust-Pakete des Kerns, aufgelistet beim Bau des Kerns
  nonisolated static func readCrates() -> [Entry] {
    guard let dir = Bundle.main.resourceURL?.appending(path: "lizenzen"), let list = try? String(contentsOf: dir.appending(path: "liste.tsv"), encoding: .utf8) else { return [] }
    return list.split(whereSeparator: \.isNewline).compactMap { let f = $0.split(separator: "\t").map(String.init); return f.count == 3 ? Entry(name: f[0], licence: f[1], url: dir.appending(path: f[2])) : nil }
  }
}
