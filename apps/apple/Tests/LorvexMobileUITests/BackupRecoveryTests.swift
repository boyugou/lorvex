import XCTest

@MainActor
final class BackupRecoveryTests: XCTestCase {
  private let app = LorvexApp()

  private func launch(_ url: String, seeding: Bool = false) {
    app.terminate()
    // The store of the first launch stays, with what was deleted from it.
    let store = app.launchArguments.firstIndex(of: "-lorvexFreshStore").map {
      Array(app.launchArguments[$0...])
    }
    app.launchArguments =
      ["-setupCompleted", "YES", "-lorvexOpenURL", url, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
      + (seeding ? ["-lorvexSeedSampleData"] : []) + (store ?? [])
    app.launch()
  }

  private func openBackups() {
    XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 30))
    let link = app.buttons["mobileSettings.open.backups"]
    for _ in 0..<4 where !link.exists || !link.isHittable { app.swipeUp(velocity: .slow) }
    link.tap()
    XCTAssertTrue(app.buttons["mobileSettings.dailyBackups.recover"].waitForExistence(timeout: 30))
  }

  private func picture(_ name: String) {
    let image = XCTAttachment(screenshot: app.screenshot())
    image.name = name
    image.lifetime = .keepAlways
    add(image)
  }

  func testADeletedHabitComesBackFromABackup() {
    continueAfterFailure = false
    launch("lorvex://dest/settings", seeding: true)
    openBackups()
    // The day's backup can be from before the sample data was there. Turning
    // backups off and on again writes another.
    let keep = app.switches["mobileSettings.dailyBackups.toggle"].firstMatch
    keep.switches.firstMatch.tap()
    let turnOff = app.buttons["Turn Off"].firstMatch
    XCTAssertTrue(turnOff.waitForExistence(timeout: 5), app.debugDescription)
    turnOff.tap()
    let recoverItems = app.buttons["mobileSettings.dailyBackups.recover"]
    XCTAssertTrue(recoverItems.waitForNonExistence(timeout: 10))
    XCTAssertTrue(keep.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    keep.switches.firstMatch.tap()
    XCTAssertTrue(recoverItems.waitForExistence(timeout: 30))

    launch("lorvex://tab/habits")
    let habit = app.staticTexts["Meditate"].firstMatch
    XCTAssertTrue(habit.waitForExistence(timeout: 30), app.debugDescription)
    habit.tap()
    let more = app.buttons["mobileHabits.detail.more"]
    XCTAssertTrue(more.waitForExistence(timeout: 8), app.debugDescription)
    more.tap()
    app.buttons["mobileHabits.detail.delete"].tap()
    let delete = app.buttons["Delete"].firstMatch
    XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
    delete.tap()
    XCTAssertTrue(habit.waitForNonExistence(timeout: 8))

    launch("lorvex://dest/settings")
    openBackups()
    app.buttons["mobileSettings.dailyBackups.recover"].tap()
    let row = app.buttons["Meditate"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
    picture("Deleted items")
    row.tap()
    let recover = app.alerts.buttons["Recover a Copy"]
    XCTAssertTrue(recover.waitForExistence(timeout: 5), app.debugDescription)
    picture("Recover a habit")
    recover.tap()
    XCTAssertTrue(app.staticTexts["Copy recovered."].waitForExistence(timeout: 10), app.debugDescription)
    picture("Recovered")

    launch("lorvex://tab/habits")
    XCTAssertTrue(habit.waitForExistence(timeout: 30), app.debugDescription)
  }
}
