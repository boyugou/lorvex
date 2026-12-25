#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @MainActor
  @Test("A tall lane gives its title more than two lines and keeps the time")
  func tallCalendarBlockUsesSpareHeight() {
    let title = "Quarterly planning workshop"
    func height(_ title: String, time: String?) -> CGFloat {
      let text = LorvexCalendarBlockText(title: title, time: time)
      return NSHostingController(rootView: text).sizeThatFits(in: CGSize(width: 70, height: 100)).height
    }
    #expect(height(title, time: "10:00") > height("Quarterly planning", time: "10:00"))
    #expect(height(title, time: "10:00") > height(title, time: nil))
  }

  @MainActor
  @Test("The room is visible in a short wide meeting but never crowds out its title or time")
  func shortMeetingPlace() throws {
    func pixels(_ location: String?, width: CGFloat) throws -> Data {
      let label = LorvexCalendarBlockText(
        title: "Design review", time: "13:00", range: "13:00–13:30", location: location,
        titleFont: LorvexDesign.Typography.primaryText
      ) { EmptyView() }
      let image = try #require(ImageRenderer(content: label.frame(width: width, height: 24)).cgImage)
      return try #require(image.dataProvider?.data) as Data
    }
    let wide = try pixels(nil, width: 480)
    let room = try pixels("Studio", width: 480)
    #expect(room != wide)
    let multiline = try pixels("Studio\nUpstairs", width: 480)
    #expect(multiline == wide)
    let narrow = try pixels(nil, width: 140)
    let crowded = try pixels("Studio", width: 140)
    #expect(crowded == narrow)
  }

  @MainActor
  @Test("Event locations yield to the clock in narrow and short lanes")
  func eventLocationFitsWithoutIncreasingTheClockRow() {
    for width: CGFloat in [100, 180, 320] {
      for height: CGFloat in [18, 36, 54, 72] {
        let proposal = CGSize(width: width, height: height)
        for location in ["Studio", "First floor\nAt the desk", String(repeating: "Station ", count: 20)] {
          let event = LorvexCalendarBlockText(
            title: "Visit", time: "16:30", range: "16:30–17:30", location: location,
            titleFont: LorvexDesign.Typography.secondaryText
          ) { EmptyView() }
          let size = NSHostingController(rootView: event).sizeThatFits(in: proposal)
          #expect(size.height <= height)
          #expect(size.width <= width)
        }
      }
    }
  }

  /// A grid block's text arranges itself inside the room the block gives it:
  /// whatever the block's height and width, the title's script, or whether it
  /// wraps, the arrangement drawn asks for no more height than the block has,
  /// so no line is cut off at the block's bottom edge. Devanagari stands in for
  /// the scripts whose lines run taller than Latin.
  @MainActor
  @Test(arguments: [CGFloat(60), 110, 200])
  func calendarBlockTextNeverOutgrowsItsBlock(width: CGFloat) {
    let titles = [
      "Team standup",
      "Draft the team offsite agenda before Friday",
      "टीम स्टैंडअप बैठक",
      "शुक्रवार से पहले टीम ऑफ़साइट का एजेंडा तैयार करें",
    ]
    let times: [(time: String?, range: String?)] = [
      ("9:30 AM", "9:30 – 9:45 AM"), ("पू 9:30", "पू 9:30–9:45"), (nil, nil),
    ]
    for height in [CGFloat(12), 14, 16, 18, 20, 24, 28, 32, 36, 40, 48, 60] {
      for title in titles {
        for sample in times {
          let event = LorvexCalendarBlockText(title: title, time: sample.time, range: sample.range)
          let task = LorvexCalendarBlockText(title: title, time: sample.time, range: sample.range) {
            Image(systemName: "circle").font(LorvexDesign.Typography.tertiaryText).frame(width: 16)
          }
          let proposal = CGSize(width: width, height: height)
          let eventHeight = NSHostingController(rootView: event).sizeThatFits(in: proposal).height
          let taskHeight = NSHostingController(rootView: task).sizeThatFits(in: proposal).height
          #expect(
            eventHeight <= height,
            "\(title) / \(sample.time ?? "no time") in \(width)×\(height) asks for \(eventHeight)")
          #expect(
            taskHeight <= height,
            "\(title) / \(sample.time ?? "no time") beside a circle in \(width)×\(height) asks for \(taskHeight)")
        }
      }
    }
  }
#endif
