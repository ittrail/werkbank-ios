#if canImport(UIKit)
import TerminalKern
import UIKit

/// Schreibmarke: gefüllt, solange die Tastatur hier schreibt, sonst nur ein Umriss. Eine eigene Ebene, damit Blinken keine Zeile neu zeichnet.
final class Caret: CALayer {
  struct Look: Equatable { var shape = CursorShape.block, focused = false, column = 0, width = 1, stamp: UInt64 = 0 }
  private(set) var look = Look()
  private var shot = Shot(), painter: Painter?
  /// `rested`: hat ausgeblinkt und steht bis zur nächsten Regung
  private var blinking: Task<Void, Never>?, rested = false

  override init() { super.init(); isHidden = true; contentsFormat = .RGBA8Uint; zPosition = 1 }
  override init(layer: Any) { super.init(layer: layer) }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }
  override func action(forKey event: String) -> (any CAAction)? { nil }

  @MainActor func show(_ l: Look, _ s: Shot, _ p: Painter, at origin: CGPoint, blinks: Bool) {
    let cell = p.faces.cell, f = CGRect(x: origin.x, y: origin.y, width: CGFloat(l.width) * cell.width, height: cell.height)
    let moved = l != look || f != frame
    if l != look || painter !== p || f.size != frame.size { look = l; shot = s; painter = p; contentsScale = p.faces.scale; setNeedsDisplay() }
    if f != frame { frame = f }
    if blinks, l.focused { if moved || blinking == nil && !rested { blink() } } else { hold(); isHidden = false }
  }
  @MainActor func hide() { hold(); isHidden = true }
  @MainActor private func hold() { blinking?.cancel(); blinking = nil; rested = false }
  /// Nach zehn Sekunden ohne Regung steht sie: Blinken weckt sonst zweimal je Sekunde den Bildschirm
  @MainActor private func blink() {
    hold(); isHidden = false
    blinking = Task { [weak self] in
      for i in 1...18 {
        try? await Task.sleep(for: .milliseconds(550), tolerance: .milliseconds(80))
        if Task.isCancelled { return }
        self?.isHidden = i % 2 == 1
      }
      self?.blinking = nil; self?.rested = true
    }
  }

  override func draw(in ctx: CGContext) {
    nonisolated(unsafe) let me = self, ctx = ctx
    MainActor.assumeIsolated { me.paint(ctx) }
  }
  @MainActor private func paint(_ ctx: CGContext) {
    guard let painter else { return }
    let cell = painter.faces.cell, px = 1 / painter.faces.scale
    ctx.setFillColor(painter.ink(painter.caret)); ctx.setStrokeColor(painter.ink(painter.caret))
    if !look.focused { ctx.setLineWidth(px * 2); ctx.stroke(bounds.insetBy(dx: px, dy: px)); return }
    switch look.shape {
    case .block:
      ctx.translateBy(x: -CGFloat(look.column) * cell.width, y: 0)
      painter.draw(shot, in: ctx, columns: look.column..<(look.column + look.width), tint: (painter.theme.cursorText, painter.caret))
    case .underline: ctx.fill(CGRect(x: 0, y: cell.height - 2, width: bounds.width, height: 2))
    case .bar: ctx.fill(CGRect(x: 0, y: 0, width: 2, height: cell.height))
    }
  }
}
#endif
