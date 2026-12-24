import SwiftUI

/// Die Seiten zu Werkbank im Netz. Ihre Adresse steht nur hier.
enum Support: CaseIterable {
  case privacy, help
  private static let site = "https://werkbank.ittrail.at/"
  func url(_ l: Lang) -> URL {
    let page = switch (self, l) { case (.privacy, .de): "datenschutz/"; case (.help, .de): "hilfe/"; case (.privacy, .en): "privacy/"; case (.help, .en): "help/" }
    return URL(string: Self.site + page)!
  }
  @MainActor var title: String { t(self == .privacy ? "ios.privacy" : "ios.help") }
}

/// Öffnet eine davon im Browser des Geräts
struct SupportLink<L: View>: View {
  let to: Support
  @ViewBuilder let label: L
  @Environment(\.openURL) private var openURL
  var body: some View { Button { openURL(to.url(Texts.current.lang)) } label: { label }.buttonStyle(RowStyle()).accessibilityLabel(to.title).accessibilityAddTraits(.isLink).accessibilityRemoveTraits(.isButton) }
}
