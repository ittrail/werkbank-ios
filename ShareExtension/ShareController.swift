import LocalAuthentication
import SwiftUI
import UIKit

/// „An Werkbank geben“: Foto oder Datei ins Projekt oder an einen Agent. Das Teilen-Ziel wählt selbst keine Verbindung an, dafür fehlen ihm Zeit und Speicher.
/// Es legt alles verschlüsselt in den gemeinsamen Ordner; übertragen wird, sobald die App offen ist. Das steht so auch am Schirm.
@objc(ShareController) final class ShareController: UIViewController {
  override func viewDidLoad() {
    super.viewDidLoad()
    let targets = Sealed.read(ShareTargets.self, from: ShareTargets.file)
    Texts.current = Texts(Lang.pick(targets?.language, system: Locale.preferredLanguages))
    let items = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
    let host = UIHostingController(rootView: ShareView(targets: targets, items: items) { [weak self] ok in
      if ok { self?.extensionContext?.completeRequest(returningItems: nil) } else { self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) }
    })
    addChild(host); host.view.frame = view.bounds; host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(host.view); host.didMove(toParent: self)
  }
}

struct ShareView: View {
  let targets: ShareTargets?, items: [NSItemProvider], done: (Bool) -> Void
  @State private var toAgent = false
  @State private var query = ""
  @State private var pick: String?
  @State private var open = false
  @State private var busy = false
  @State private var problem: String?
  @State private var handover = Handover()
  @FocusState private var focused: Bool

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 4) { Heading(t("app.shareTitle")); Spacer(); IconButton(.close, t("common.close")) { done(!handover.given.isEmpty) } }.bar().padding(.leading, 20).padding(.trailing, 8).padding(.top, 14).padding(.bottom, 6)
      if let targets, !targets.projects.isEmpty {
        if open { choose(targets) } else {
          VStack(spacing: 26) { OwnMark(size: 76); Button(t("app.unlock")) { Task { await unlock() } }.buttonStyle(.plate(.main)) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else { Text(t("app.shareEmpty")).foregroundStyle(Color.ink2).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }
    .foregroundStyle(Color.ink).background { Color.tisch.ignoresSafeArea() }
    .task { await unlock() }
  }
  /// Projektnamen zeigt auch das Teilen-Ziel nur dem, der die App öffnen dürfte
  private func unlock() async {
    guard targets?.locked == true else { open = true; return }
    // Beim Aufgehen gilt das Blatt für iOS noch nicht als sichtbar, und die Frage scheitert sofort: Dann gleich noch einmal
    for _ in 0..<12 {
      do { open = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: t("app.unlockReason")); return }
      catch LAError.notInteractive { try? await Task.sleep(for: .milliseconds(250)) } catch { return }
    }
  }

  @ViewBuilder private func choose(_ all: ShareTargets) -> some View {
    let places = Dictionary(all.projects.map { ($0.id, $0) }) { a, _ in a }, q = query.trimmingCharacters(in: .whitespaces)
    Segments(label: t("app.shareTitle"), options: [(false, t("app.shareProject")), (true, t("app.shareAgent"))], value: $toAgent).padding(.horizontal, 20).padding(.vertical, 8).onChange(of: toAgent) { pick = nil }
    TextField(text: $query, prompt: Text(t(toAgent ? "dialogs.giveSearch" : "dialogs.moveSearch")).foregroundStyle(Color.ink2)) { Text(t(toAgent ? "dialogs.giveSearch" : "dialogs.moveSearch")) }.autocorrectionDisabled().focused($focused).field(focused: focused).padding(.horizontal, 20).padding(.bottom, 8)
    ScrollView {
      LazyVStack(spacing: 0) {
        if toAgent {
          ForEach(all.agents.filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || (places[$0.project]?.name.localizedCaseInsensitiveContains(q) ?? false) }, id: \.id) { a in if let p = places[a.project] { row(a.id, p, a.title, "\(p.name), \(p.pc)") } }
        } else { ForEach(all.projects.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }, id: \.id) { p in row(p.id, p, p.name, p.pc) } }
      }
      .padding(.horizontal, 20)
    }
    VStack(alignment: .leading, spacing: 10) {
      if let problem { Text(problem).font(.subheadline.weight(.medium)).foregroundStyle(Color.rot).fixedSize(horizontal: false, vertical: true) }
      Button { hand(all) } label: { HStack(spacing: 10) { if busy { ProgressView() }; Text(t("app.shareGo")) } }.buttonStyle(.plate(.main, wide: true)).disabled(pick == nil || busy)
      Text(t("app.shareLater")).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, 20).padding(.vertical, 12).background(Color.tisch2).overlay(alignment: .top) { Color.linie.frame(height: 1) }
  }
  private func row(_ id: String, _ p: ShareTargets.Place, _ title: String, _ sub: String) -> some View {
    let on = pick == id
    return Button { pick = id } label: {
      HStack(spacing: 13) {
        Mark(hue: p.hue, mark: p.mark, size: 34)
        VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.medium)).lines(2); Text(sub).font(.footnote).foregroundStyle(Color.ink2).lines(1) }
        Spacer(minLength: 0)
        Circle().strokeBorder(on ? Color.gruen : .linie2, lineWidth: on ? 6 : 1.5).frame(width: 20, height: 20)
      }
      .multilineTextAlignment(.leading).padding(.vertical, 9).frame(minHeight: 52).contentShape(.rect)
    }
    .buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }

  private func hand(_ all: ShareTargets) {
    guard let pick else { return }
    let agent = toAgent ? all.agents.first { $0.id == pick } : nil
    busy = true; problem = nil
    Task {
      var h = handover; let out = await h.run(items, project: agent?.project ?? pick, session: agent?.id)
      handover = h; busy = false
      switch out {
      case .done: done(true)
      case .nothing: problem = t("app.shareNothing")
      case .noSpace: problem = t("app.errStorage")
      case .skipped(let l): problem = l.count == 1 ? t("ios.shareSkipped", ["name": l[0]]) : t("ios.shareSkippedMany", ["n": l.count])
      }
    }
  }
}
