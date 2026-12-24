import SwiftUI
import UniformTypeIdentifiers
import WerkbankKern

extension UTType {
  /// Eine Zeile aus Werkbank. Mit Absicht nicht `public.data`: Kein Feld, das Dateien annimmt, soll sie für eine halten.
  static let pulled = UTType(exportedAs: "at.ittrail.werkbank.zeile")
}

/// Was gerade gezogen wird: An den Rand geöffnet steht es daneben, auf einem Agent kommt der Hinweis in dessen Eingabe. Wie am Desktop, und alles davon geht auch über die Menüs.
struct Pull {
  let name: String, route: Route?, gift: Gift?
  static func session(_ s: Session) -> Pull { Pull(name: s.title, route: .session(s.id), gift: nil) }
  static func project(_ p: Project) -> Pull { Pull(name: p.name, route: .project(p.id, .agents), gift: nil) }
  static func asset(_ a: Asset) -> Pull { Pull(name: a.name, route: .asset(a.id), gift: .asset(a)) }
  static func meeting(_ m: Meeting) -> Pull { Pull(name: m.name, route: .meeting(m.id, project: m.projectId), gift: .meeting(m)) }
}

extension Gift {
  var project: String { switch self { case .asset(let a): a.projectId; case .meeting(let m): m.projectId; case .text(_, let p), .files(_, let p): p } }
  /// Eine Aufnahme kann nur lesen, wer auf demselben PC arbeitet; Dateien wandern als Kopie hinüber
  @MainActor func reaches(_ s: Session, _ store: Store) -> Bool {
    guard store.rights(s.id).work, s.live?.here ?? true else { return false }
    return switch self {
    case .meeting: store.project(s.projectId)?.peer == store.project(project)?.peer
    case .asset(let a): store.rights(a.id).online
    case .text, .files: true
    }
  }
  @MainActor func text(for s: Session, _ store: Store) async throws -> String {
    switch self {
    case .asset(let a): return "\"\(try await store.client.assetPath(asset: a.id, session: s.id))\" "
    case .meeting(let m): return t("session.giveMeetingText", ["file": "\"\(try await store.client.meetingProtocol(meeting: m.id))\""]) + " "
    case .text(let x, _): return x + " "
    case .files(let l, _): return try await files(l, to: s.projectId, store)
    }
  }
  @MainActor func files(_ l: [URL], to project: String, _ store: Store) async throws -> String {
    var out = ""; for u in l { out += "\"\(try await store.client.upload(project: project, name: u.lastPathComponent, path: u.path, progress: nil))\" " }; return out
  }
}
extension Store {
  /// Legt den Hinweis in die Eingabe des Agents, ohne ihn abzuschicken: in die Zeile seines Terminals, wenn das gerade zu sehen ist, sonst ins Schreibfeld unter dem Verlauf.
  /// Ist im Terminal eine Frage offen, nimmt es keinen Text, sondern eine Antwort. Dann kommt er ebenfalls ins Schreibfeld, und die Meldungszeile sagt es.
  func give(_ g: Gift, to s: Session) async throws {
    let x = try await g.text(for: s, self), now = session(s.id) ?? s, seen = now.ptyId.flatMap { viewed.ptys.contains($0) ? $0 : nil }
    if let seen, !now.wantsKeys { console(seen).insert(x); return }
    drafts[s.id] = (drafts[s.id].map { $0.hasSuffix(" ") ? $0 : $0 + " " } ?? "") + x
    if seen != nil { tell(t("app.giftWaits")) }
  }
}

extension View {
  /// Diese Zeile lässt sich ziehen, sobald es zwei Hälften geben kann. `nil`: hier gerade nicht
  func pulls(_ p: Pull?) -> some View { modifier(Pulls(pull: p)) }
}
/// Reist mit dem Vorgang mit. Wer annimmt, bekommt innerhalb der App dasselbe Objekt wieder.
private final class Carrier: NSItemProvider, @unchecked Sendable {
  let pull: Pull
  init(_ p: Pull) { pull = p; super.init() }
}
private struct Pulls: ViewModifier {
  let pull: Pull?
  @Environment(Nav.self) private var nav
  func body(content: Content) -> some View {
    if nav.wide, let pull {
      content.onDrag {
        // Hier nichts vermerken: SwiftUI fragt in einer Liste auch die Nachbarzeile, und beim zweiten Ziehen derselben Zeile gar nicht mehr.
        // Andere Apps sehen davon nichts, auch keinen Namen
        let p = Carrier(pull); p.registerDataRepresentation(forTypeIdentifier: UTType.pulled.identifier, visibility: .ownProcess) { $0(Data(), nil); return nil }; return p
      } preview: {
        Text(pull.name).font(.body.weight(.medium)).lineLimit(1).foregroundStyle(Color.ink).padding(.horizontal, 14).padding(.vertical, 10).background(Color.tisch, in: .rect(cornerRadius: 7))
      }
    } else { content }
  }
}

/// Wo eine gezogene Zeile landen würde
enum Aim: Equatable {
  case left, right, tab, agent
  /// Am Rand daneben, solange es erst eine Hälfte gibt. In der Mitte zuerst der Agent, wenn er damit etwas anfangen kann.
  static func at(_ x: CGFloat, of width: CGFloat, panes: Int, opens: Bool, agent: Bool) -> Aim? {
    if opens, panes == 1 { if x < width * 0.22 { return .left }; if x > width * 0.78 { return .right } }
    return agent ? .agent : opens ? .tab : nil
  }
  @MainActor var text: String { switch self { case .left: t("common.dropLeft"); case .right: t("common.dropRight"); case .tab: t("common.dropTab"); case .agent: t("common.dropAgent") } }
}
struct AimSign: View {
  let aim: Aim
  var body: some View {
    GeometryReader { g in
      let half = aim == .left || aim == .right
      ZStack {
        RoundedRectangle(cornerRadius: 6).fill(Color.gruen.opacity(0.14)); RoundedRectangle(cornerRadius: 6).strokeBorder(Color.gruen, lineWidth: 3)
        Text(aim.text).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(Color.ink).padding(.horizontal, 14).padding(.vertical, 10).background(Color.tisch, in: .rect(cornerRadius: 7))
          .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.linie) }.padding(12)
      }
      .frame(width: half ? g.size.width / 2 : g.size.width).frame(maxWidth: .infinity, alignment: aim == .right ? .trailing : .leading)
    }
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// Nimmt gezogene Zeilen in einer Hälfte an; über der Tableiste öffnet alles als Tab. Liegt über allem, denn Listen und Webseiten nehmen jedes Ablegen, auch wenn sie nichts damit anfangen.
/// Getroffen wird sie nur von dem, was hier gezogen wird: Berührungen gehen hindurch, und was von draußen kommt, bekommen Schreibfeld, Terminal und Assets.
struct Landing: UIViewRepresentable {
  static let bar: CGFloat = 46
  /// Ob das, was gerade gezogen wird, aus dieser App kommt. Jedes eigene Ziehen beginnt mit einer Berührung in diesem Fenster; kommt es von draußen, zeigt sich das beim ersten Nachsehen.
  static var own = false
  let index: Int, nav: Nav, store: Store
  @Binding var aim: Aim?
  final class Spot: UIView, UIDropInteractionDelegate {
    var land: Landing
    init(_ l: Landing) { land = l; super.init(frame: .zero); addInteraction(UIDropInteraction(delegate: self)) }
    required init?(coder _: NSCoder) { nil }
    override func hitTest(_ p: CGPoint, with event: UIEvent?) -> UIView? {
      guard Landing.own, let event, bounds.contains(p) else { return nil }
      // Fürs Ziehen kennt UIKit eine eigene Art von Ereignis, die es nicht benennt
      switch event.type { case .touches, .motion, .remoteControl, .presses, .scroll, .hover, .transform: return nil; @unknown default: return self }
    }
    private func pull(_ s: any UIDropSession) -> Pull? { s.localDragSession?.items.lazy.compactMap { ($0.itemProvider as? Carrier)?.pull }.first }
    private func target(_ g: Gift?) -> Session? {
      guard case .session(let id)? = land.nav.panes[safe: land.index]?.route, let s = land.store.session(id), let g, g.reaches(s, land.store) else { return nil }
      return s
    }
    private func find(_ s: any UIDropSession) -> Aim? {
      guard let p = pull(s) else { return nil }
      let at = s.location(in: self), opens = p.route != nil
      return at.y < Landing.bar ? (opens ? .tab : nil) : Aim.at(at.x, of: bounds.width, panes: land.nav.panes.count, opens: opens, agent: target(p.gift) != nil)
    }
    private func show(_ a: Aim?) { if land.aim != a { land.aim = a } }
    func dropInteraction(_: UIDropInteraction, canHandle s: any UIDropSession) -> Bool { Landing.own = s.hasItemsConforming(toTypeIdentifiers: [UTType.pulled.identifier]); return Landing.own }
    func dropInteraction(_: UIDropInteraction, sessionDidUpdate s: any UIDropSession) -> UIDropProposal { let a = find(s); show(a); return UIDropProposal(operation: a == nil ? .cancel : .copy) }
    func dropInteraction(_: UIDropInteraction, sessionDidExit _: any UIDropSession) { show(nil) }
    func dropInteraction(_: UIDropInteraction, sessionDidEnd _: any UIDropSession) { show(nil) }
    func dropInteraction(_: UIDropInteraction, performDrop s: any UIDropSession) {
      let a = find(s), nav = land.nav, store = land.store, index = land.index; show(nil)
      guard let a, let p = pull(s) else { return }
      if a == .agent, let g = p.gift, let s = target(g) { nav.focus = index; Task { do { try await store.give(g, to: s) } catch { store.fail(error) } } }
      else if let r = p.route { nav.drop(r, on: index, side: a == .left ? .leading : a == .right ? .trailing : nil) }
    }
  }
  func makeUIView(context _: Context) -> Spot { Spot(self) }
  func updateUIView(_ v: Spot, context _: Context) { v.land = self }
}
