/// Nationale Zeichensätze und die Strichzeichen des VT100 (ESC ( 0), übertragen aus common/data/Charsets.ts
struct Charset {
  private let map: [UInt32]
  private init(_ from: String, _ to: String) {
    var m = (0..<128).map { UInt32($0) }
    for (a, b) in zip(from.unicodeScalars, to.unicodeScalars) { m[Int(a.value)] = b.value }
    map = m
  }
  @inline(__always) subscript(_ c: UInt32) -> UInt32 { map[Int(c)] }

  /// `known` sagt, ob es den Buchstaben gibt; „B“ ist ASCII und braucht keine Tabelle
  static func named(_ f: UInt32) -> (known: Bool, set: Charset?) {
    if f == 0x42 { return (true, nil) }
    let s = all[f]
    return (s != nil, s)
  }
  private static let all: [UInt32: Charset] = {
    let swedish = Charset(#"[\]^`{|}~"#, "ÄÖÅÜéäöåü"), danish = Charset(#"@[\]^`{|}~"#, "ÄÆØÅÜäæøåü"), finnish = Charset(#"@[\]^`{|}~"#, "ÉÄÖÅÜéäöåü")
    let named: [(String, Charset)] = [
      ("0", Charset("`abcdefghijklmnopqrstuvwxyz{|}~", "◆▒␉␌␍␊°±␤␋┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│≤≥π≠£·")),
      ("A", Charset("#", "£")), ("4", Charset(#"#@[\]{|}~"#, "£¾i½|¨f¼´")), ("C", swedish), ("5", swedish),
      ("R", Charset(#"#@[\]{|}~"#, "£à°ç§éùè¨")), ("Q", Charset(#"@[\]^`{|}~"#, "àâçêîôéùèû")), ("K", Charset(#"@[\]{|}~"#, "§ÄÖÜäöüß")),
      ("Y", Charset(#"#@[\]`{|}~"#, "£§°çéùàòèì")), ("E", danish), ("6", danish), ("Z", Charset(#"#@[\]{|}"#, "£§¡Ñ¿°ñç")), ("H", finnish), ("7", finnish),
      ("=", Charset(#"#@[\]^_`{|}~"#, "ùàéçêîèôäöüû")),
    ]
    return Dictionary(uniqueKeysWithValues: named.map { ($0.unicodeScalars.first!.value, $1) })
  }()
}
