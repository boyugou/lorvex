import LorvexCore
import Testing

// 2026-09-22 is a Tuesday: weekday 3 in the Gregorian convention.
private func parse(_ text: String, languages: [String] = ["en"]) -> LorvexCaptureParse {
  LorvexCaptureParser.parse(text, lists: [], todayWeekday: 3, today: "2026-09-22", languages: languages)
}

/// The day a repeat ends on ("until December 31"), which belongs to the
/// repeat and is neither the day the task is planned for nor the day it is due.
@Suite("Capture parser repeat end")
struct CaptureParserRepeatEndTests {
  @Test("An English until-date ends the repeat and plans nothing")
  func englishUntil() {
    let line = parse("Water plants every Monday until December 31")
    #expect(line.title == "Water plants")
    #expect(line.recurrence?.freq == .weekly)
    #expect(line.recurrence?.byDay == ["MO"])
    #expect(line.recurrence?.until == "2026-12-31")
    #expect(line.recurrenceStartOffset == 6)
    #expect(line.dueDayOffset == nil)
    #expect(line.plannedDayOffset == nil)
    #expect(line.phrases.map(\.kind) == [.repeats, .repeats])

    let daily = parse("Stretch every day till Oct 5")
    #expect(daily.title == "Stretch")
    #expect(daily.recurrence?.until == "2026-10-05")
    #expect(parse("Stretch every day until 2027-01-31").recurrence?.until == "2027-01-31")
    #expect(parse("Stretch every day until next Friday").recurrence?.until == "2026-10-02")
  }

  @Test("The end applies to the repeat whichever side of it the phrase is on")
  func phraseBeforeTheRepeat() {
    let line = parse("Until December 31 water plants every Monday")
    #expect(line.recurrence?.until == "2026-12-31")
    #expect(line.title == "water plants")
  }

  @Test("An until-date with no repeat, or one no occurrence can reach, stays in the title")
  func untilWithoutARepeat() {
    let noRepeat = parse("Work until Friday")
    #expect(noRepeat.recurrence == nil)
    #expect(noRepeat.title.contains("until"))

    // The end is before the first Monday (September 28).
    let tooEarly = parse("Water plants every Monday until September 24")
    #expect(tooEarly.recurrence?.until == nil)
    #expect(tooEarly.title == "Water plants until September 24")
    #expect(!tooEarly.phrases.contains { $0.text.lowercased().contains("until") })
  }

  @Test("A Chinese until-date ends the repeat")
  func chineseUntil() {
    let line = parse("每周一浇花直到12月31日", languages: ["zh-Hans"])
    #expect(line.title == "浇花")
    #expect(line.recurrence?.until == "2026-12-31")
    #expect(line.recurrence?.byDay == ["MO"])
    #expect(line.plannedDayOffset == nil)
    #expect(line.dueDayOffset == nil)
    #expect(parse("每天拉伸截止到10月5日为止", languages: ["zh-Hans"]).recurrence?.until == "2026-10-05")
  }

  @Test("A repeat's summary names its end")
  func previewNamesTheEnd() throws {
    let ending = LorvexCapturePreview(
      parse: parse("Water plants every Monday until December 31"), logicalDay: "2026-09-22")
    let plain = LorvexCapturePreview(parse: parse("Water plants every Monday"), logicalDay: "2026-09-22")
    let endingLabel = try #require(ending.words.first { $0.id == "repeats" }).label
    let plainLabel = try #require(plain.words.first { $0.id == "repeats" }).label
    #expect(endingLabel.hasPrefix(plainLabel))
    #expect(endingLabel != plainLabel)
  }
}
