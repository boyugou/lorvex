import LorvexCore
import Testing

// 2026-09-22 is a Tuesday: weekday 3 in the Gregorian convention.
private func parse(_ text: String, languages: [String] = ["en"]) -> LorvexCaptureParse {
  LorvexCaptureParser.parse(text, lists: [], todayWeekday: 3, today: "2026-09-22", languages: languages)
}

/// A clock time written as a bound or as an offset from now names no time to
/// start: a task's time is a clock time on a day, and "by 3pm" or "in 30
/// minutes" is neither. The phrase stays in the title, so what the person
/// wrote is not lost, and no start time or length is invented from it.
@Suite("Capture parser deadlines and offsets")
struct CaptureParserDeadlineTests {
  @Test("An English deadline clock stays in the title and sets no time")
  func englishDeadlineClock() {
    for (text, title) in [
      ("Submit report by 3pm", "Submit report by 3pm"),
      ("Reply before noon", "Reply before noon"),
      ("Call back after 6pm", "Call back after 6pm"),
      ("Send invoice no later than 17:00", "Send invoice no later than 17:00"),
    ] {
      let line = parse(text)
      #expect(line.title == title, "\(text)")
      #expect(line.startMinutes == nil, "\(text)")
      #expect(line.estimatedMinutes == nil, "\(text)")
      #expect(line.plannedTime == nil, "\(text)")
      #expect(!line.phrases.contains { $0.kind == .time }, "\(text)")
    }
  }

  @Test("The clock after an English due day is the deadline's and stays in the title")
  func englishDueDayClock() {
    let line = parse("Submit report by tomorrow at 3pm")
    #expect(line.title == "Submit report at 3pm")
    #expect(line.dueDayOffset == 1)
    #expect(line.plannedDayOffset == nil)
    #expect(line.startMinutes == nil)

    let friday = parse("Report due Friday, 5:30pm")
    #expect(friday.title == "Report, 5:30pm")
    #expect(friday.dueDayOffset == 3)
    #expect(friday.startMinutes == nil)
  }

  @Test("A clock that is a start time, or a range, is still read")
  func englishTimesStillRead() {
    let meeting = parse("Meeting tomorrow at 3pm")
    #expect(meeting.title == "Meeting")
    #expect(meeting.plannedDayOffset == 1)
    #expect(meeting.startMinutes == 15 * 60)

    let focus = parse("Focus from 9am until noon")
    #expect(focus.startMinutes == 9 * 60)
    #expect(focus.estimatedMinutes == 180)

    // A due day and a start time that are separate phrases are both kept.
    let both = parse("Submit report by Friday, meeting at 3pm")
    #expect(both.dueDayOffset == 3)
    #expect(both.startMinutes == 15 * 60)
  }

  @Test("A Chinese deadline clock stays in the title and sets no time")
  func chineseDeadlineClock() {
    for (text, title) in [
      ("下午3点前提交报告", "下午3点前提交报告"),
      ("提交报告 3点半之前", "提交报告 3点半之前"),
      ("15:30前提交报告", "15:30前提交报告"),
    ] {
      for languages in [["zh-Hans"], ["en"], ["en", "zh-Hans"]] {
        let line = parse(text, languages: languages)
        #expect(line.title == title, "\(text) \(languages)")
        #expect(line.startMinutes == nil, "\(text) \(languages)")
        #expect(line.plannedTime == nil, "\(text) \(languages)")
      }
    }
  }

  @Test("The day before a Chinese deadline clock is the due day")
  func chineseDueDayClock() {
    let leading = parse("明天下午3点前提交报告", languages: ["zh-Hans"])
    #expect(leading.title == "下午3点前提交报告")
    #expect(leading.dueDayOffset == 1)
    #expect(leading.plannedDayOffset == nil)
    #expect(leading.startMinutes == nil)

    let trailing = parse("提交报告 周五下午5点前", languages: ["zh-Hans"])
    #expect(trailing.title == "提交报告 下午5点前")
    #expect(trailing.dueDayOffset == 3)
  }

  @Test("A Chinese start time, a range, and 前往 are still read as before")
  func chineseTimesStillRead() {
    let start = parse("明天下午3点开会", languages: ["zh-Hans"])
    #expect(start.title == "开会")
    #expect(start.plannedDayOffset == 1)
    #expect(start.startMinutes == 15 * 60)

    let range = parse("下午3点到5点开会", languages: ["zh-Hans"])
    #expect(range.startMinutes == 15 * 60)
    #expect(range.estimatedMinutes == 120)

    let trip = parse("3点前往机场", languages: ["zh-Hans"])
    #expect(trip.startMinutes == 15 * 60)
    #expect(trip.title == "前往机场")
  }

  @Test("A Chinese offset from now stays whole in the title and is no length")
  func chineseRelativeOffset() {
    for (text, title) in [
      ("30分钟后提醒我开会", "30分钟后提醒我开会"),
      ("2小时后给Alex打电话", "2小时后给Alex打电话"),
      ("半小时以后看一下", "半小时以后看一下"),
      ("再过一个半小时出发", "再过一个半小时出发"),
      ("两小时内回复邮件", "两小时内回复邮件"),
    ] {
      for languages in [["zh-Hans"], ["en", "zh-Hans"]] {
        let line = parse(text, languages: languages)
        #expect(line.title == title, "\(text) \(languages)")
        #expect(line.estimatedMinutes == nil, "\(text) \(languages)")
        #expect(line.startMinutes == nil, "\(text) \(languages)")
      }
    }
    // A length that is a duration is still one.
    let meeting = parse("开会30分钟", languages: ["zh-Hans"])
    #expect(meeting.title == "开会")
    #expect(meeting.estimatedMinutes == 30)
    // The English offset kept the same way before.
    #expect(parse("Call Alex in 2 hours").title == "Call Alex in 2 hours")
  }

  @Test("A Japanese, Korean or French offset from now is no length either")
  func otherLanguagesRelativeOffset() {
    for (text, language) in [
      ("30分後に会議のリマインド", "ja"), ("1時間以内に返信", "ja"),
      ("30분 후에 회의 알림", "ko"), ("2시간 뒤에 전화", "ko"),
      ("Rappeler dans 30 minutes", "fr"), ("Appeler d'ici 2 heures", "fr"),
    ] {
      let line = parse(text, languages: [language])
      #expect(line.title == text, "\(text)")
      #expect(line.estimatedMinutes == nil, "\(text)")
    }
    // A length that is a duration is still one.
    #expect(parse("会議 30分", languages: ["ja"]).estimatedMinutes == 30)
    #expect(parse("회의 30분", languages: ["ko"]).estimatedMinutes == 30)
    #expect(parse("Réunion 30 minutes", languages: ["fr"]).estimatedMinutes == 30)
  }

  @Test("A time block stays inside its day and keeps the start the line named")
  func plannedTimeStaysInTheDay() {
    let late = parse("Work on report tomorrow 11pm to 1am")
    #expect(late.startMinutes == 23 * 60)
    #expect(late.plannedTime == (23 * 60)..<(24 * 60))

    #expect(parse("Party 10pm to 1am").plannedTime == (22 * 60)..<(24 * 60))
    #expect(parse("Sync 2pm to 4pm").plannedTime == (14 * 60)..<(16 * 60))
    #expect(parse("Sync at 2pm").plannedTime == (14 * 60)..<(14 * 60 + 30))
  }
}
