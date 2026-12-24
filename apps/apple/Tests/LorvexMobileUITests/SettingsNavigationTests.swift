import XCTest

final class SettingsNavigationTests: XCTestCase {
  @MainActor
  private func openSettings() -> LorvexApp {
    continueAfterFailure = false
    let app = LorvexApp()
    app.launchArguments = [
      "-setupCompleted", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
      "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://dest/settings",
    ]
    app.launch()
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20))
    return app
  }

  @MainActor
  private func open(_ page: String, in app: LorvexApp) {
    let link = app.buttons["mobileSettings.open.\(page)"]
    for _ in 0..<4 where !link.exists || !link.isHittable {
      app.swipeUp(velocity: .slow)
    }
    XCTAssertTrue(link.isHittable, page)
    link.tap()
  }

  @MainActor
  private func back(_ app: LorvexApp, to title: String = "Settings") {
    app.navigationBars.firstMatch.buttons.firstMatch.tap()
    XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 6))
  }

  @MainActor
  func testAppearanceAndAccessSettings() {
    let app = openSettings()
    for mode in ["dark", "light", "system"] {
      let choice = app.buttons["mobileSettings.appearance.\(mode)"]
      XCTAssertTrue(choice.waitForExistence(timeout: 6))
      choice.tap()
      XCTAssertTrue(choice.isSelected)
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = "Appearance \(mode)"
      shot.lifetime = .keepAlways
      add(shot)
    }
    for (page, id) in [
      ("sync", "mobileSettings.cloudSync.mode"), ("calendar", "mobileSettings.calendar.enabled"),
      ("notifications", "mobileSettings.badgeEnabled"),
    ] {
      open(page, in: app)
      XCTAssertTrue(app.switches[id].firstMatch.waitForExistence(timeout: 6), page)
      back(app)
    }
  }

  @MainActor
  func testDataChoicesSurviveNavigationAndDiagnosticsStayOffTheMainPage() {
    let app = openSettings()
    open("export", in: app)
    let categories = app.buttons["mobileDataExport.categories"]
    XCTAssertTrue(categories.waitForExistence(timeout: 6))
    categories.tap()
    let clear = app.buttons["mobileDataExport.selectAll"]
    XCTAssertTrue(clear.waitForExistence(timeout: 6))
    clear.tap()
    back(app, to: "Data Export")
    let json = app.buttons["mobileDataExport.json"]
    XCTAssertFalse(json.isEnabled)
    back(app)
    open("export", in: app)
    XCTAssertTrue(json.waitForExistence(timeout: 6))
    XCTAssertFalse(json.isEnabled)
    back(app)
    for (page, id) in [
      ("restore", "mobileDataImport.pick"), ("backups", "mobileSettings.dailyBackups.toggle"),
      ("activity", "settings.activity.retention.picker"), ("diagnostics", "mobileDiagnostics.recent"),
    ] {
      open(page, in: app)
      XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.waitForExistence(timeout: 6), page)
      back(app)
    }
    XCTAssertFalse(app.descendants(matching: .any)["mobileDiagnostics.recent"].firstMatch.exists)
    let version = app.descendants(matching: .any)["mobileSettings.about.version"].firstMatch
    if !version.exists || !version.isHittable { app.swipeUp() }
    XCTAssertTrue(version.exists)
  }
}
