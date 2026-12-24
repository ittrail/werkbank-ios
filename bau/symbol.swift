// Zeichnet das App-Symbol in den drei Fassungen von iOS: hell, dunkel, eingefärbt. Aufruf am Mac, im Ordner des Projekts: swift bau/symbol.swift
// Dieselbe Marke wie am Desktop (werkbank/assets/werkbank.png): gelbe gelochte Scheibe an lackiertem Blech.
import AppKit
import CoreText

let n: CGFloat = 1024, out = "App/Design/Bilder.xcassets/AppIcon.appiconset"
CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "Rahmen/Gestaltung/schriften/D-DIN-Bold.ttf") as CFURL, .process, nil)
let tile = NSImage(contentsOfFile: "Rahmen/Gestaltung/bilder/hammerschlag.png")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
func rgb(_ v: Int) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }

func draw(_ name: String, ground: Int, disc: Int, edge: Int, ink: Int, grain: CGFloat) throws {
  let c = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  c.setFillColor(rgb(ground)); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
  if grain > 0 { c.saveGState(); c.setAlpha(grain); c.draw(tile, in: CGRect(x: 0, y: 0, width: 760, height: 760), byTiling: true); c.restoreGState() }
  let m = CGPoint(x: n / 2, y: n / 2 + 8), r: CGFloat = 376, hole = CGRect(x: m.x - 50, y: m.y + 208, width: 100, height: 100)
  func ring(_ dy: CGFloat, _ col: CGColor) { let p = CGMutablePath(); p.addEllipse(in: CGRect(x: m.x - r, y: m.y - r + dy, width: 2 * r, height: 2 * r)); p.addEllipse(in: hole.offsetBy(dx: 0, dy: dy)); c.addPath(p); c.setFillColor(col); c.fillPath(using: .evenOdd) }
  // Schatten am Blech, dann die Kante, dann die Scheibe: So liegt sie auf, statt zu schweben
  c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -26), blur: 34, color: CGColor(gray: 0, alpha: 0.5)); ring(-14, rgb(edge)); c.restoreGState()
  ring(-14, rgb(edge)); ring(0, rgb(disc))
  c.setStrokeColor(rgb(ink)); c.setLineWidth(17); c.strokeEllipse(in: CGRect(x: m.x - r + 42, y: m.y - r + 42, width: 2 * (r - 42), height: 2 * (r - 42)))
  let line = CTLineCreateWithAttributedString(NSAttributedString(string: "W", attributes: [.font: NSFont(name: "D-DIN-Bold", size: 480)!, .foregroundColor: NSColor(cgColor: rgb(ink))!]))
  let b = CTLineGetImageBounds(line, c); c.textPosition = CGPoint(x: m.x - b.midX, y: m.y - 78 - b.midY); CTLineDraw(line, c)
  let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(out)/\(name).png") as CFURL, "public.png" as CFString, 1, nil)!
  CGImageDestinationAddImage(d, c.makeImage()!, nil); guard CGImageDestinationFinalize(d) else { throw CocoaError(.fileWriteUnknown) }
}
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
try draw("hell", ground: 0x3E5246, disc: 0xFFD02B, edge: 0xC79A00, ink: 0x1C1902, grain: 1)
try draw("dunkel", ground: 0x18201B, disc: 0xF2C21F, edge: 0x9C7800, ink: 0x1C1902, grain: 0.7)
try draw("farbig", ground: 0x000000, disc: 0xE8E8E8, edge: 0x8A8A8A, ink: 0x111111, grain: 0)
