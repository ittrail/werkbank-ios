#if canImport(UIKit)
import UIKit

/// Weiß, wo die Bildschirmtastatur steht. `keyboardLayoutGuide` taugt dafür nicht: In einer TabView von SwiftUI setzt iOS ihn für alles
/// darin zurück, sobald die Tastatur steht (nachgemessen mit 27.2), und die Tastenleiste läge dahinter. Die Meldungen stimmen überall.
@MainActor final class Keyboard {
  static let shared = Keyboard()
  static let moves = Notification.Name("WerkbankTerminal.keyboard")
  /// In Punkten des Schirms; leer, wenn keine zu sehen ist
  private(set) var frame = CGRect.zero
  private(set) var duration = 0.0, curve = UIView.AnimationOptions.curveEaseInOut
  /// Für welchen Schirm und welche Lage `frame` gilt
  private weak var screen: UIScreen?
  private var size = CGSize.zero, waiting = false, hid = Date.distantPast

  private init() {
    for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] n in
        let to = name == UIResponder.keyboardWillHideNotification ? .zero : n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
        let d = n.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0, c = n.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 0
        let on = n.object as? UIScreen
        MainActor.assumeIsolated {
          guard let self else { return }
          let same = to == self.frame && !self.turned
          self.screen = on; self.size = on?.bounds.size ?? .zero
          if same { return }
          if to.isEmpty { self.hid = .now }
          self.frame = to; self.duration = d; self.curve = .init(rawValue: c << 16)
          NotificationCenter.default.post(name: Self.moves, object: nil)
        }
      }
    }
  }
  private var turned: Bool { !frame.isEmpty && screen.map { $0.bounds.size != size } ?? false }
  /// Beim Drehen kommt die neue Lage der Tastatur erst noch: Am iPhone gilt so lange die alte, am iPad ist sie kurz ganz weg und steht
  /// dann eine halbe Sekunde irgendwo, obwohl weiter getippt wird. Wer jetzt schon rechnet, rechnet zweimal.
  func turning(typing: Bool) -> Bool { turned || typing && !docked && Date.now.timeIntervalSince(hid) < Self.patience }
  private var docked: Bool { !frame.isEmpty && frame.width >= size.width - 1 && frame.maxY >= size.height - 1 }
  private static let patience = 0.8
  /// Kommt keine, gilt nach einer Weile, was da ist
  func settle() {
    if waiting { return }
    waiting = true
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience + 0.05) { [self] in
      waiting = false
      if turned, let screen { size = screen.bounds.size }
      NotificationCenter.default.post(name: Self.moves, object: nil)
    }
  }
  /// So viel verdeckt sie unten von `v`. Eine schwebende oder geteilte Tastatur am iPad verdeckt nichts Bestimmtes; ihr weicht niemand aus.
  func covers(_ v: UIView) -> CGFloat {
    guard let screen = v.window?.windowScene?.screen, screen === self.screen ?? screen, !frame.isEmpty, frame.maxY >= screen.bounds.maxY - 1 else { return 0 }
    return min(v.bounds.height, max(0, v.bounds.maxY - v.convert(frame, from: screen.coordinateSpace).minY))
  }
}
#endif
