import SwiftUI
import WebKit

/// Nur Adressen für den Browser. Ein Eintrag vom PC könnte sonst jede App auf diesem Gerät anstoßen.
func browsable(_ s: String) -> URL? {
  guard let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), !(u.host() ?? "").isEmpty else { return nil }
  return u
}

/// Wacht darüber, was eine Seite vom PC draußen öffnen will. Ein Skript kann einen Link anklicken, und für WebKit ist das dasselbe wie ein Finger: Darum geht nichts von selbst
/// hinaus. Gefragt wird nur kurz nach einem echten Tippen, für jedes Tippen einmal, und nie zwei Fragen zugleich.
@MainActor @Observable final class Outside: NSObject, UIGestureRecognizerDelegate {
  private(set) var asked: URL?
  @ObservationIgnored private var tapped: ContinuousClock.Instant?
  @ObservationIgnored private var answered: ContinuousClock.Instant?
  /// VoiceOver und Schaltersteuerung aktivieren Links, ohne dass ein Tippen ankommt
  @ObservationIgnored var assisted: () -> Bool = { UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning }

  func watch(_ v: UIView) {
    let g = UITapGestureRecognizer(target: self, action: #selector(tap)); g.cancelsTouchesInView = false; g.delegate = self; v.addGestureRecognizer(g)
  }
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
  @objc func tap() { tapped = .now }

  /// Liefert, ob daraus eine Frage geworden ist. Alles andere wird verworfen, nicht aufgehoben.
  @discardableResult func wants(_ u: URL?) -> Bool {
    // Eine überlange Adresse trägt Daten hinaus und keinen Weg. Zu lesen wäre sie auch nicht mehr.
    guard asked == nil, let u = u.flatMap({ browsable($0.absoluteString) }), u.absoluteString.count <= 8000 else { return false }
    let byHand = tapped.map { $0.duration(to: .now) < .seconds(2) } ?? false
    guard byHand || (assisted() && answered.map { $0.duration(to: .now) > .seconds(5) } ?? true) else { return false }
    tapped = nil; asked = u; return true
  }
  func answer(_ yes: Bool) {
    guard let u = asked else { return }
    asked = nil; tapped = nil; answered = .now
    if yes { UIApplication.shared.open(u) }
  }
}

private struct OutsideSheet: View {
  let url: URL
  let answer: (Bool) -> Void
  var body: some View {
    SheetPage(title: t("app.outsideTitle"), go: t("app.outsideGo"), run: { answer(true) }, other: (t("app.outsideKeep"), { answer(false) })) {
      Text(t("app.outsideText")).fixedSize(horizontal: false, vertical: true)
      Text(url.absoluteString).font(.mono(14, .body)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tisch2, in: .rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.linie) }
    }
    .presentationDetents([.medium, .large])
  }
}
extension View {
  /// Zeigt die Frage, sobald die Seite hinauswill
  func asksOutside(_ o: Outside) -> some View {
    sheet(isPresented: Binding { o.asked != nil } set: { if !$0 { o.answer(false) } }) { if let u = o.asked { OutsideSheet(url: u) { o.answer($0) } } }
  }
}
