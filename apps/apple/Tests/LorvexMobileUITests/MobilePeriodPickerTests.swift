import XCTest

final class MobilePeriodPickerTests: XCTestCase {
  @MainActor func testSingleCharacterPeriodsStayEasyToTap() {
    checkPeriods(language: "zh-Hans", locale: "zh_CN")
  }

  @MainActor func testLongerPeriodLabelsKeepTheirNeighbors() {
    checkPeriods(language: "de", locale: "de_DE")
  }

  @MainActor private func checkPeriods(language: String, locale: String) {
    let app = LorvexApp()
    for (route, identifier, count) in [
      ("review", "review.mode.picker", 2), ("calendar/week", "mobileCalendar.presentationToggle", 3),
    ] {
      app.launchArguments = [
        "-setupCompleted", "YES", "-lorvexSeedSampleData", "-lorvexOpenURL", "lorvex://tab/\(route)",
        "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
      ]
      app.launch()
      let control = app.segmentedControls[identifier]
      guard control.waitForExistence(timeout: 25) else {
        XCTFail("Missing \(identifier)")
        continue
      }
      let buttons = control.buttons.allElementsBoundByIndex
      XCTAssertEqual(buttons.count, count)
      let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      attachment.name = "\(language) \(identifier)"
      attachment.lifetime = .keepAlways
      add(attachment)
      let frame = control.frame
      for segment in buttons {
        XCTAssertGreaterThanOrEqual(segment.frame.width, 44)
        XCTAssertTrue(segment.isHittable)
      }
      if let target = buttons.last {
        target.tap()
        // One tap must change both the selection and the visible page,
        // including while the Day toolbar is receiving its share payload.
        XCTAssertTrue(target.wait(for: \.isSelected, toEqual: true, timeout: 5))
        if route == "review" {
          XCTAssertTrue(app.buttons["review.week.date"].waitForExistence(timeout: 8))
          buttons[0].tap()
          XCTAssertTrue(app.buttons["review.day.date"].waitForExistence(timeout: 8))
          XCTAssertTrue(buttons[0].isSelected)
        }
        XCTAssertEqual(control.frame.midX, frame.midX, accuracy: 1)
        XCTAssertEqual(control.frame.width, frame.width, accuracy: 1)
      }
    }
  }
}
