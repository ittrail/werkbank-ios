import LocalAuthentication
import SwiftUI
import WerkbankKern

/// App-Sperre mit Gesicht, Finger oder Gerätecode. Wer das Handy hat, kann am PC arbeiten: Darum ist sie an, sobald eine Verbindung „Arbeiten“ erlaubt.
@MainActor @Observable final class AppLock {
  private(set) var locked = false
  private(set) var covered = false
  private(set) var asking = false
  @ObservationIgnored private var left: ContinuousClock.Instant?
  @ObservationIgnored private var window: UIWindow?
  /// Wer die Tasten hatte, bevor das Fenster der Sperre sie nahm
  @ObservationIgnored private weak var under: UIWindow?
  @ObservationIgnored private var waiting: (@MainActor () -> Void)?
  @ObservationIgnored private let settings: Settings
  @ObservationIgnored private let possible: () -> Bool
  @ObservationIgnored private let ask: () async -> Bool
  init(_ s: Settings, possible: @escaping () -> Bool = { AppLock.possible }, ask: @escaping () async -> Bool = { (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: t("app.unlockReason"))) == true }) {
    settings = s; self.possible = possible; self.ask = ask
  }

  /// Hat das Gerät überhaupt etwas zum Entsperren?
  static var possible: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
  static var method: String { let c = LAContext(); _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil); return switch c.biometryType { case .faceID: "Face ID"; case .touchID: "Touch ID"; case .opticID: "Optic ID"; default: t("app.passcode") } }
  func active(_ store: Store?) -> Bool { guard let store, !store.demo, possible() else { return false }; return settings.lock ?? store.peers.contains { $0.granted?.level == .work } }

  /// Tut es, sobald jemand davor sitzt, der die App öffnen darf. Ein Link von außen soll nicht unter der Sperre schon zu verbinden beginnen. Es zählt nur der letzte.
  func whenOpen(_ go: @escaping @MainActor () -> Void) { if locked || covered { waiting = go } else { go() } }
  /// Kürzel erreichen die App auch, wenn nur das Fenster der Sperre zu sehen ist
  func key(_ go: () -> Void) { if !locked, !covered { go() } }
  private func opened() { if !locked, !covered, let go = waiting { waiting = nil; go() } }

  func start(_ store: Store?) { if active(store) { locked = true }; show() }
  func leave(_ store: Store?) {
    covered = true; if left == nil { left = .now }
    // Beim Sofort-Sperren schon jetzt: Beim Zurückkommen darf kein Bild durchblitzen
    if active(store), settings.lockAfter == 0 { locked = true }
    show()
  }
  func enter(_ store: Store?) {
    if let left, active(store), left.duration(to: .now) >= .seconds(settings.lockAfter) { locked = true }
    left = nil; covered = false; show(); opened()
  }
  func unlock() async {
    guard locked, !asking else { return }
    asking = true; defer { asking = false }
    if await ask() { locked = false; show(); opened() }
  }
  /// Eigenes Fenster über allem, auch über Blättern und Menüs
  private func show() {
    guard locked || covered else {
      NotificationCenter.default.removeObserver(self)
      if let w = window { w.windowScene?.windows.forEach { $0.accessibilityElementsHidden = false }; w.isHidden = true; window = nil; (under ?? w.windowScene?.windows.first { $0.windowLevel == .normal && !$0.isHidden })?.makeKey() }
      return
    }
    guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
    let w = UIWindow(windowScene: scene); w.windowLevel = .alert + 1
    w.rootViewController = UIHostingController(rootView: LockCover(lock: self).preferredColorScheme(settings.theme.scheme))
    // Auch die Tasten gehören jetzt der Sperre: Mit einer Tastatur ließe sich sonst blind bedienen, was darunter offen ist
    under = scene.keyWindow; w.makeKeyAndVisible(); window = w
    for o in scene.windows where o !== w { silence(o) }
    for n in [UIWindow.didBecomeVisibleNotification, UIWindow.didBecomeKeyNotification] { NotificationCenter.default.addObserver(self, selector: #selector(appeared), name: n, object: nil) }
  }
  /// Was verdeckt ist, liest auch VoiceOver nicht vor
  private func silence(_ o: UIWindow) { o.endEditing(true); o.accessibilityElementsHidden = true }
  /// Startet die App langsam, entsteht ihr Fenster erst nach dem der Sperre. Es liegt dann zwar darunter, wäre aber vorzulesen und nähme sich die Tasten.
  @objc private func appeared(_ n: Notification) {
    guard let w = window, let o = n.object as? UIWindow, o !== w, o.windowLevel < w.windowLevel, o.windowScene === w.windowScene else { return }
    silence(o)
    if n.name == UIWindow.didBecomeKeyNotification { under = o; w.makeKey() }
  }
}
struct LockCover: View {
  let lock: AppLock
  var body: some View {
    VStack(spacing: 26) {
      OwnMark(size: 88)
      if lock.locked, !lock.covered { Button(t("app.unlock")) { Task { await lock.unlock() } }.buttonStyle(.plate(.main)) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).background { Pegboard().ignoresSafeArea() }
    .task(id: lock.covered) { if !lock.covered { await lock.unlock() } }
    .accessibilityElement(children: .contain).accessibilityLabel(t("app.locked"))
  }
}
