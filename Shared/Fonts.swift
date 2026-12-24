import SwiftUI

/// Fließtext in der Systemschrift; Überschriften, Marken und Zahlen auf Schildern in D-DIN, dem freien Verwandten der Bahnschrift vom Desktop.
extension Font {
  static func engraved(_ size: CGFloat, _ style: Font.TextStyle = .body, bold: Bool = true) -> Font { .custom(bold ? "D-DIN-Bold" : "D-DIN", size: size, relativeTo: style) }
  /// Schmal, für Namen unter den Marken
  static func engravedNarrow(_ size: CGFloat, _ style: Font.TextStyle = .caption) -> Font { .custom("D-DINCondensed-Bold", size: size, relativeTo: style) }
  /// Für Marken: Ihre Größe folgt der Disc, nicht dem Text
  static func stamped(_ size: CGFloat) -> Font { .custom("D-DINCondensed-Bold", fixedSize: size) }
  static func mono(_ size: CGFloat, _ style: Font.TextStyle = .footnote, bold: Bool = false) -> Font { .custom(bold ? "CascadiaMono-Bold" : "CascadiaMono-Regular", size: size, relativeTo: style) }
}

/// Gravierte Überschrift. In dieser Schrift trennt iOS keine Wörter, in großen Stufen bräche es sie mitten durch: „Zugangscod|e“. Darum bekommt der Text dort Trennstellen mit.
struct Heading: View {
  let text: String, size: CGFloat, style: Font.TextStyle
  @Environment(\.dynamicTypeSize) private var type
  init(_ text: String, _ size: CGFloat = 22, _ style: Font.TextStyle = .title2) { self.text = text; self.size = size; self.style = style }
  var body: some View {
    Text(type.isAccessibilitySize ? text.hyphenated(Texts.current.locale) : text).font(.engraved(size, style)).fixedSize(horizontal: false, vertical: true).accessibilityLabel(text).accessibilityAddTraits(.isHeader)
  }
}
extension String {
  /// Weiche Trennzeichen in langen Wörtern, wo die Sprache es erlaubt. Zu sehen ist davon nur, was am Zeilenende steht.
  func hyphenated(_ locale: Locale) -> String {
    let all = self as NSString, out = NSMutableString(string: self), l = locale as CFLocale
    guard CFStringIsHyphenationAvailableForLocale(l) else { return self }
    var cuts: [Int] = []
    all.enumerateSubstrings(in: NSRange(location: 0, length: all.length), options: [.byWords, .substringNotRequired]) { _, r, _, _ in
      guard r.length > 7 else { return }
      var end = r.location + r.length
      while true {
        let at = CFStringGetHyphenationLocationBeforeIndex(all, end, CFRange(location: r.location, length: r.length), 0, l, nil)
        guard at != kCFNotFound, at > r.location, at < end else { break }
        cuts.append(at); end = at
      }
    }
    for at in cuts.sorted(by: >) { out.insert("\u{AD}", at: at) }
    return out as String
  }
}
