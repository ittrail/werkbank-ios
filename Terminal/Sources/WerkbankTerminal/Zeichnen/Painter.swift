#if canImport(UIKit)
import CoreText
import TerminalKern
import UIKit

struct Mark: Equatable { var columns: Range<Int>, active: Bool }

/// Abschrift einer Zeile: alles, was zum Zeichnen nötig ist, ohne das Terminal dahinter
struct Shot {
  var cells: [Cell] = [], combined: [Int: String] = [:], ext: [Int: Extended] = [:]
  var cols = 0, selected: Range<Int>?, marks: [Mark] = [], links: [Range<Int>] = []
  subscript(_ i: Int) -> Cell { i < cells.count ? cells[i] : Cell() }
  func text(_ i: Int) -> String {
    let c = self[i]
    return c.isCombined ? combined[i] ?? "" : c.code == 0 ? "" : String(Character(Unicode.Scalar(c.code) ?? "\u{FFFD}"))
  }
}

/// Zeichnet Zeilen. Die Farbregeln sind die von xterm.js am Desktop: Fett hellt die ersten acht Farben auf, Schrift hält den
/// Mindestkontrast von 4,5 (matte die Hälfte), Auswahl mischt sich mit farbigem Grund.
@MainActor final class Painter {
  private(set) var faces: Faces
  private(set) var theme: Theme
  private var table: [RGB], fore: RGB, back: RGB
  private(set) var caret: RGB
  private var contrast: [UInt64: RGB] = [:], inks: [RGB: CGColor] = [:]
  private struct Sprite { let line: CTLine, width: CGFloat, box: CGRect }
  private var sprites: [String: Sprite] = [:]

  init(faces: Faces, theme: Theme, colors: [Int: RGB] = [:]) {
    self.faces = faces; self.theme = theme
    table = Theme.table(theme.ansi)
    for (i, c) in colors where i < 256 { table[i] = c }
    fore = colors[256] ?? theme.foreground; back = colors[257] ?? theme.background; caret = colors[258] ?? theme.cursor
  }
  var background: CGColor { ink(back) }

  func ink(_ c: RGB) -> CGColor {
    if let i = inks[c] { return i }
    let i = CGColor(srgbRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1)
    if inks.count > 4096 { inks = [:] } // ein Farbverlauf in 24 Bit kennt kein Ende
    inks[c] = i
    return i
  }
  private func resolve(_ v: UInt32, bold: Bool, _ plain: RGB) -> RGB {
    switch v & Cell.modeMask {
    case Cell.p16, Cell.p256: let i = Int(v & 255); return table[bold && i < 8 ? i + 8 : i]
    case Cell.rgb: return v & Cell.rgbMask
    default: return plain
    }
  }
  private static func blend(_ a: RGB, _ b: RGB) -> RGB {
    func mix(_ s: RGB) -> RGB { ((a >> s & 255) + (b >> s & 255) + 1) / 2 << s }
    return mix(16) | mix(8) | mix(0)
  }
  private struct Tone { var bg: RGB?, fg: RGB, dim: Bool }
  private func tone(_ c: Cell, _ x: Int, _ s: Shot) -> Tone {
    let inverse = c.fg & Cell.inverse != 0, bold = c.fg & Cell.bold != 0
    let f = resolve(inverse ? c.bg : c.fg, bold: bold && !inverse, inverse ? back : fore)
    var bg: RGB? = inverse ? resolve(c.fg, bold: false, fore) : c.bg & Cell.modeMask == 0 ? nil : resolve(c.bg, bold: false, back)
    var fg = f, dim = c.bg & Cell.dim != 0
    let block = Lines.has(c.code) && c.code != 0x23BF
    if s.selected?.contains(x) == true {
      if block { fg = bg == nil ? Painter.blend(f, theme.selection) : f }
      bg = bg.map { Painter.blend($0, theme.selection) } ?? theme.selection
      dim = false
    }
    for m in s.marks where m.columns.contains(x) { bg = m.active ? theme.activeMatch : theme.match; dim = false }
    if !block {
      let b = bg ?? back, key = UInt64(b) << 32 | UInt64(fg) << 1 | (dim ? 1 : 0)
      if let e = contrast[key] { fg = e } else {
        fg = Contrast.ensure(b, fg, dim ? 2.25 : 4.5)
        if contrast.count > 8192 { contrast = [:] }
        contrast[key] = fg
      }
    }
    return Tone(bg: bg, fg: fg, dim: dim)
  }

  /// Zeichnet die Zeile; Ursprung oben links, `columns` nur einen Ausschnitt (für die Schreibmarke)
  func draw(_ s: Shot, in ctx: CGContext, columns: Range<Int>? = nil, tint: (fg: RGB, bg: RGB)? = nil) {
    let cell = faces.cell, w = cell.width, h = cell.height, range = columns ?? 0..<s.cols
    func rect(_ a: Int, _ b: Int) -> CGRect { CGRect(x: CGFloat(a) * w, y: 0, width: CGFloat(b - a) * w, height: h) }
    ctx.setFillColor(tint.map { ink($0.bg) } ?? background); ctx.fill(rect(range.lowerBound, range.upperBound))
    var tones: [Tone] = []
    tones.reserveCapacity(range.count)
    var x = range.lowerBound
    while x < range.upperBound {
      let c = s[x], n = max(1, min(c.width, range.upperBound - x))
      var t = tone(c, x, s)
      if let tint { t = Tone(bg: nil, fg: Contrast.ensure(tint.bg, tint.fg, 4.5), dim: false) }
      for _ in 0..<n { tones.append(t) }
      x += n
    }
    // Grund in Stücken gleicher Farbe
    x = range.lowerBound
    while x < range.upperBound {
      let bg = tones[x - range.lowerBound].bg
      var e = x + 1
      while e < range.upperBound, tones[e - range.lowerBound].bg == bg { e += 1 }
      if let bg { ctx.setFillColor(ink(bg)); ctx.fill(rect(x, e)) }
      x = e
    }
    // Schrift: y zeigt hier nach oben
    var glyphs: [CGGlyph] = [], spots: [CGPoint] = [], font = faces.mono[0], fg: RGB = 0, dim = false
    ctx.saveGState(); ctx.translateBy(x: 0, y: h); ctx.scaleBy(x: 1, y: -1); ctx.textMatrix = .identity
    let base = h - faces.baseline
    func flush() {
      if glyphs.isEmpty { return }
      ctx.setAlpha(dim ? 0.5 : 1); ctx.setFillColor(ink(fg))
      CTFontDrawGlyphs(font, glyphs, spots, glyphs.count, ctx)
      glyphs.removeAll(keepingCapacity: true); spots.removeAll(keepingCapacity: true)
    }
    var hand: [Int] = []
    x = range.lowerBound
    while x < range.upperBound {
      let c = s[x]
      // Zwei Buchstaben einer Flagge sind zwei Zellen, aber ein Bild
      let flag = columns == nil && x + 1 < range.upperBound && Painter.isFlagLetter(c) && Painter.isFlagLetter(s[x + 1]), n = flag ? 2 : max(1, c.width)
      defer { x += n }
      if !c.hasContent || c.fg & Cell.invisible != 0 || (c.code == 0x20 && !c.isCombined) { continue }
      let t = tones[x - range.lowerBound]
      if !c.isCombined, Lines.has(c.code) { hand.append(x); continue }
      let face = (c.fg & Cell.bold != 0 ? 1 : 0) | (c.bg & Cell.italic != 0 ? 2 : 0)
      if !c.isCombined, n == 1, let g = faces.glyph(c.code, face) {
        if t.fg != fg || t.dim != dim || font !== faces.mono[face] { flush(); fg = t.fg; dim = t.dim; font = faces.mono[face] }
        glyphs.append(g); spots.append(CGPoint(x: CGFloat(x) * w, y: base))
        continue
      }
      flush(); fg = t.fg; dim = t.dim
      ctx.setAlpha(dim ? 0.5 : 1); ctx.setFillColor(ink(fg))
      let free = n == 1 && x + 1 < s.cols && (!s[x + 1].hasContent || s[x + 1].code == 0x20) && s[x + 1].width == 1
      other(flag ? s.text(x) + s.text(x + 1) : s.text(x), at: CGFloat(x) * w, cells: n, room: free && columns == nil, face: face, base: base, ctx)
    }
    flush()
    ctx.restoreGState()
    for x in hand {
      let t = tones[x - range.lowerBound]
      ctx.setAlpha(t.dim ? 0.5 : 1); ctx.setFillColor(ink(t.fg))
      Lines.draw(s[x].code, rect(x, x + max(1, s[x].width)), ctx, scale: faces.scale, width: faces.size / 14)
    }
    ctx.setAlpha(1)
    decorate(s, tones, range, ctx)
  }

  private static func isFlagLetter(_ c: Cell) -> Bool { (0x1F1E6...0x1F1FF).contains(c.code) && !c.isCombined }

  /// Zeichen, die nicht aus Cascadia Mono kommen: Symbole, Emoji, Schriften anderer Sprachen, Zeichen mit Zusätzen.
  /// Sie stehen mittig in ihren Zellen und werden höchstens verkleinert, nie abgeschnitten.
  private func other(_ text: String, at x: CGFloat, cells n: Int, room: Bool, face: Int, base: CGFloat, _ ctx: CGContext) {
    let w = CGFloat(n) * faces.cell.width, plain = text.unicodeScalars.filter { $0.value != 0xFE0F && $0.value != 0xFE0E && $0.value != 0x200B }
    guard let first = plain.first else { return }
    if n == 1, plain.count == 1, let p = faces.symbol(first.value) {
      var g = p.glyph, box = CGRect.zero
      CTFontGetBoundingRectsForGlyphs(p.font, .horizontal, &g, &box, 1)
      if box.width <= 0 { return }
      // Etwas über den Rand ist erlaubt, sonst wären Sterne und Haken neben der Schrift zu klein
      let k = min(1, w * 1.12 / box.width, faces.cell.height * 0.9 / max(1, box.height)), center = faces.ascent * 0.36
      ctx.saveGState()
      ctx.translateBy(x: x + w / 2 - box.midX * k, y: k < 1 ? base + center - box.midY * k : base); ctx.scaleBy(x: k, y: k)
      CTFontDrawGlyphs(p.font, &g, [CGPoint.zero], 1, ctx)
      ctx.restoreGState()
      return
    }
    let key = "\(face)\(text)"
    let s: Sprite
    if let have = sprites[key] { s = have } else {
      // Eine Zelle breit heißt Schriftzeichen, zwei heißt Bild: ℹ käme sonst als blaues Kästchen
      let a = NSAttributedString(string: n == 1 && plain.count == 1 && first.value < 0x1F000 ? String(first) + "\u{FE0E}" : text, attributes: [.init(kCTFontAttributeName as String): faces.mono[face], .init(kCTForegroundColorFromContextAttributeName as String): true, .init(kCTLigatureAttributeName as String): 0])
      let line = CTLineCreateWithAttributedString(a)
      s = Sprite(line: line, width: CTLineGetTypographicBounds(line, nil, nil, nil), box: CTLineGetBoundsWithOptions(line, .useGlyphPathBounds))
      if sprites.count > 2048 { sprites = [:] }
      sprites[key] = s
    }
    let have = room ? w * 2 : w, k = min(1, have / max(1, s.width), faces.cell.height / max(1, s.box.height))
    ctx.saveGState()
    ctx.translateBy(x: x + (min(have, max(w, s.width * k)) - s.width * k) / 2, y: k < 1 ? base * k + (1 - k) * faces.cell.height * 0.3 : base); ctx.scaleBy(x: k, y: k)
    ctx.textPosition = .zero
    CTLineDraw(s.line, ctx)
    ctx.restoreGState()
    // Die Textposition gehört nicht zum gesicherten Zustand; ohne das rutschte alles, was in der Zeile noch kommt
    ctx.textMatrix = .identity; ctx.textPosition = .zero
  }

  private func decorate(_ s: Shot, _ tones: [Tone], _ range: Range<Int>, _ ctx: CGContext) {
    let px = 1 / faces.scale, t = faces.underline, w = faces.cell.width, h = faces.cell.height
    let y = min(h - t, ((faces.baseline + max(t, faces.size * 0.11)) / px).rounded() * px)
    for x in range {
      let c = s[x]
      if c.fg & (Cell.underline | Cell.strike) == 0, c.bg & (Cell.overline | Cell.extended) == 0, !s.links.contains(where: { $0.contains(x) }) { continue }
      let tone = tones[x - range.lowerBound], l = CGFloat(x) * w
      ctx.setAlpha(tone.dim ? 0.5 : 1); ctx.setFillColor(ink(tone.fg))
      if c.bg & Cell.overline != 0 { ctx.fill(CGRect(x: l, y: 0, width: w, height: t)) }
      if c.fg & Cell.strike != 0 { ctx.fill(CGRect(x: l, y: ((faces.baseline - faces.size * 0.26) / px).rounded() * px, width: w, height: t)) }
      let ext = c.bg & Cell.extended != 0 ? s.ext[x] : nil
      if c.fg & Cell.underline != 0 {
        if let e = ext, e.color & Cell.modeMask != 0, e.color != 0x3FF_FFFF { ctx.setFillColor(ink(resolve(e.color, bold: false, fore))) }
        line(ext?.style ?? .single, x: l, y: y, w: w, t: t, px: px, index: x, ctx)
      } else if ext?.link != nil || s.links.contains(where: { $0.contains(x) }) {
        // Ohne Mauszeiger verrät nur der Strich, dass man hier tippen kann
        line(.dotted, x: l, y: y, w: w, t: t, px: px, index: x, ctx)
      }
    }
    ctx.setAlpha(1)
  }
  private func line(_ style: UnderlineStyle, x: CGFloat, y: CGFloat, w: CGFloat, t: CGFloat, px: CGFloat, index: Int, _ ctx: CGContext) {
    let h = faces.cell.height
    switch style {
    case .none, .single: ctx.fill(CGRect(x: x, y: y, width: w, height: t))
    case .double:
      ctx.fill(CGRect(x: x, y: y, width: w, height: t))
      ctx.fill(CGRect(x: x, y: min(h - t, y + 2 * t), width: w, height: t))
    case .dotted, .dashed:
      // Über Zellgrenzen hinweg gleichmäßig: Der Takt hängt an der Zeile, nicht an der Zelle
      let on = style == .dotted ? t : t * 3, step = style == .dotted ? t * 2 : t * 5
      var a = (x / step).rounded(.down) * step
      while a < x + w { let l = max(a, x), r = min(a + on, x + w); if r > l { ctx.fill(CGRect(x: l, y: y, width: r - l, height: t)) }; a += step }
    case .curly:
      let a = min(t * 1.5, (h - y) / 2), m = min(y + t / 2, h - a - t / 2)
      ctx.saveGState(); ctx.clip(to: CGRect(x: x, y: 0, width: w, height: h)); ctx.setLineWidth(t)
      ctx.move(to: CGPoint(x: x, y: m))
      ctx.addCurve(to: CGPoint(x: x + w, y: m), control1: CGPoint(x: x + w / 2, y: m - 2.4 * a), control2: CGPoint(x: x + w / 2, y: m + 2.4 * a))
      ctx.replacePathWithStrokedPath(); ctx.fillPath(); ctx.restoreGState()
    }
  }
}

/// Eine gezeichnete Zeile. Der Inhalt bleibt auf der Grafikseite liegen; beim Rollen bewegt sich nur die Ebene.
final class RowLayer: CALayer {
  /// So weit reicht die Ebene links und rechts über die Zellen hinaus: Punkte und Sterne sind breiter als eine Zelle
  static let over: CGFloat = 4
  var shot = Shot()
  var painter: Painter?
  /// Woran sich zeigt, ob neu gezeichnet werden muss
  var stamp: UInt64 = 0, row = -1

  override init() { super.init(); isOpaque = true; needsDisplayOnBoundsChange = false; contentsFormat = .RGBA8Uint }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }
  override func action(forKey event: String) -> (any CAAction)? { nil }
  override func draw(in ctx: CGContext) {
    // Ebenen kennen keine Fäden, gezeichnet wird hier aber nur auf dem Hauptfaden
    nonisolated(unsafe) let me = self, ctx = ctx
    MainActor.assumeIsolated {
      guard let p = me.painter else { return }
      ctx.setFillColor(p.background); ctx.fill(me.bounds)
      ctx.translateBy(x: RowLayer.over, y: 0)
      p.draw(me.shot, in: ctx)
    }
  }
}
#endif
