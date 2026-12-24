import XCTest

/// Dreht das Gerät und lässt es so stehen, für Bildschirmfotos im Querformat. Läuft nur auf Zuruf: `-only-testing WerkbankUITests/TurnTests/testLandscape`
@MainActor final class TurnTests: XCTestCase {
  private func turn(_ o: UIDeviceOrientation) { let a = XCUIApplication(); a.launchArguments = ["-demo", "voll"]; a.launch(); XCUIDevice.shared.orientation = o; Thread.sleep(forTimeInterval: 2) }
  func testLandscape() { turn(.landscapeLeft); XCTAssertEqual(XCUIDevice.shared.orientation, .landscapeLeft) }
  func testPortrait() { turn(.portrait); XCTAssertEqual(XCUIDevice.shared.orientation, .portrait) }
}
