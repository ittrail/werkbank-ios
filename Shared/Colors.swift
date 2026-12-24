import SwiftUI
import UIKit

/// Farben, Maße und Zeichen stehen in `gestaltung/` des Client-Kerns, für beide Apps gleich. Hier nur, was sie zur Laufzeit braucht.
extension Color {
  /// „#rrggbb“ aus dem Stand einer Gegenstelle; nil bei allem anderen
  init?(hex: String) {
    guard hex.count == 7, hex.first == "#", let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
    self.init(uiColor: UIColor(rgb: v))
  }
}
