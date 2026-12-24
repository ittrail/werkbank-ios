import XCTest

/// Flüssigkeit mit 3000 Sitzungen und langem Verlauf
@MainActor final class SpeedTests: AppCase {
  private func scroll(_ what: XCUIElement) {
    let o = XCTMeasureOptions(); o.iterationCount = 5
    measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: o) { what.swipeUp(velocity: .fast); what.swipeUp(velocity: .fast); what.swipeDown(velocity: .fast) }
  }
  func testBoardWithThousands() { start("viele"); let l = app.collectionViews.firstMatch; see(l); scroll(l) }
  func testLongHistory() { start("viele", "session:demo-1"); let l = app.scrollViews.firstMatch; see(l); Thread.sleep(forTimeInterval: 2); scroll(l) }
  func testLaunch() { app.launchArguments = ["-demo", "viele", "-lang", "de"]; let o = XCTMeasureOptions(); o.iterationCount = 5; measure(metrics: [XCTApplicationLaunchMetric()], options: o) { app.launch() } }
}
