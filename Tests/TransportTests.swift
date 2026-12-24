import Foundation
import Testing
import WerkbankKern
@testable import Werkbank

/// Die einzige Ausnahme für unverschlüsseltes Laden gilt dem eigenen Gerät
@MainActor struct TransportTests {
  @Test func onlyTheLoopbackMayBePlain() throws {
    let rules = try #require(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any]); #expect(Array(rules.keys) == ["NSExceptionDomains"])
    let all = try #require(rules["NSExceptionDomains"] as? [String: [String: Any]]); #expect(Array(all.keys) == ["127.0.0.1"]); #expect(all["127.0.0.1"]?["NSIncludesSubdomains"] == nil)
  }
  /// Adressen im eigenen Netz fehlen hier mit Absicht: iOS 27.2 lässt sie trotz dieser Regel durch (siehe project.yml)
  @Test func plainTextToPublicNamesIsRefused() async {
    do { _ = try await URLSession(configuration: .ephemeral).data(from: URL(string: "http://werkbank.example/")!); Issue.record("geladen") }
    catch { #expect((error as? URLError)?.code == .appTransportSecurityRequiresSecureConnection, "\((error as NSError).code)") }
  }
}
