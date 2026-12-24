#if canImport(UIKit)
import SwiftUI

/// Das Terminal samt Tastenleiste, Suche und Hinweis auf die Größe. Füllt den Platz, den es bekommt, und weicht der Tastatur selbst aus.
public struct TerminalScreen: View {
  private let model: TerminalModel
  public init(model: TerminalModel) { self.model = model }
  public var body: some View { Host(model: model).id(ObjectIdentifier(model)).ignoresSafeArea(.all, edges: .bottom) }

  private struct Host: UIViewRepresentable {
    let model: TerminalModel
    func makeUIView(context _: Context) -> Pane { Pane(model: model) }
    func updateUIView(_: Pane, context _: Context) {}
  }
}
#endif
