import Foundation
import LorvexCore
@testable import LorvexApple
@testable import LorvexMobile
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

  @Test("A cadence before a valid end works like every day")
  func adverbsWithEnds() {
    for (word, unit) in [
      ("daily", TaskRecurrenceRule(freq: .daily)), ("weekly", .init(freq: .weekly)),
      ("monthly", .init(freq: .monthly)), ("yearly", .init(freq: .yearly)),
      ("annually", .init(freq: .yearly)),
    ] {
      let line = parse("Stretch \(word) until Jan 31")
      var expected = unit
      expected.until = "2027-01-31"
      #expect(line.recurrence == expected)
      #expect(line.resolvedDueDayOffset == 0)
      #expect(line.plannedDayOffset == nil)
      #expect(line.title == "Stretch")
      #expect(line.phrases.map(\.text) == [word, "until Jan 31"])
    }
    let timed = parse("Stretch DAILY till next Friday at 10am #health")
    #expect(timed.recurrence?.until == "2026-10-02")
    #expect(timed.plannedTime == 600..<630)
    #expect(timed.tags == ["health"])
    for title in ["Weekly review", "Read the daily until further notice", "Read daily until Feb 30"] {
      #expect(parse(title).recurrence == nil)
    }
  }

  @Test("An until-date limits a repeat and stays an ordinary deadline on its own")
  func localizedEnds() {
    for (language, cadence, end) in [
      ("ja", "毎日", "12月31日まで"), ("ko", "매일", "12월 31일까지"),
      ("fr", "tous les jours", "jusqu’au 31 décembre"), ("de", "jeden Tag", "bis zum 31. Dezember"),
      ("it", "ogni giorno", "fino al 31 dicembre"), ("es", "todos los días", "hasta el 31 de diciembre"),
      ("pt", "todos os dias", "até 31 de dezembro"), ("ru", "каждый день", "до 31 декабря"),
    ] {
      let line = parse("Yoga \(cadence) \(end)", languages: [language])
      #expect(line.recurrence?.freq == .daily, "\(language)")
      #expect(line.recurrence?.until == "2026-12-31", "\(language)")
      #expect(line.title == "Yoga", "\(language)")
      #expect(line.resolvedDueDayOffset == 0, "\(language)")
      #expect(line.plannedDayOffset == nil, "\(language)")
      #expect(line.phrases.map(\.kind) == [.repeats, .repeats], "\(language)")
      let ordinary = parse("Yoga \(end)", languages: [language])
      #expect(ordinary.dueDayOffset == 100, "\(language)")
      #expect(ordinary.recurrence == nil)
    }
  }

  @Test(
    "A repeat stops on the day that is a deadline for one task",
    arguments: [
      ("ar", "كل يوم", "حتى الجمعة"), ("bn", "প্রতিদিন", "শুক্রবার পর্যন্ত"), ("el", "κάθε μέρα", "μέχρι την Παρασκευή"),
      ("fa", "هر روز", "تا جمعه"), ("he", "כל יום", "עד יום שישי"), ("hi", "हर दिन", "शुक्रवार तक"),
      ("id", "setiap hari", "sampai Jumat"), ("ms", "setiap hari", "hingga Jumaat"), ("mr", "दररोज", "शुक्रवारपर्यंत"),
      ("nl", "elke dag", "tot en met vrijdag"), ("pl", "codziennie", "do piątku"),
      ("ro", "în fiecare zi", "până vineri"),
      ("ta", "தினமும்", "வெள்ளிக்கிழமை வரை"), ("te", "ప్రతి రోజు", "శుక్రవారం వరకు"), ("th", "ทุกวัน", "จนถึงวันศุกร์"),
      ("tr", "her gün", "cumaya kadar"), ("uk", "щодня", "до п'ятниці"), ("ur", "ہر روز", "جمعہ تک"),
      ("vi", "mỗi ngày", "đến thứ Sáu"),
    ])
  func untilFriday(language: String, cadence: String, end: String) {
    let line = parse("Yoga \(cadence) \(end)", languages: [language])
    #expect(line.title == "Yoga")
    #expect(line.recurrence?.freq == .daily)
    #expect(line.recurrence?.until == "2026-09-25")
    #expect(line.resolvedDueDayOffset == 0)
    #expect(line.phrases.map(\.kind) == [.repeats, .repeats])
    let single = parse("Yoga \(end)", languages: [language])
    #expect(single.dueDayOffset == 3)
    #expect(single.recurrence == nil)
  }

  @Test(
    "A word that only means before keeps the first deadline of a repeat",
    arguments: [
      ("bn", "প্রতিদিন", "শুক্রবারের মধ্যে"), ("fa", "هر روز", "تا قبل از جمعه"), ("id", "setiap hari", "sebelum Jumat"),
      ("nl", "elke dag", "uiterlijk vrijdag"), ("th", "ทุกวัน", "ภายในวันศุกร์"), ("tr", "her gün", "en geç cuma"),
      ("vi", "mỗi ngày", "trước thứ Sáu"),
    ])
  func beforeFriday(language: String, cadence: String, end: String) {
    let line = parse("Yoga \(cadence) \(end)", languages: [language])
    #expect(line.dueDayOffset == 3)
    #expect(line.recurrence?.freq == .daily)
    #expect(line.recurrence?.until == nil)
  }

  @Test("A valid boundary also frees a final adverb in other languages")
  func localizedAdverbs() {
    for (language, phrase) in [
      ("fr", "quotidiennement jusqu’au 31 décembre"), ("it", "quotidianamente fino al 31 dicembre"),
      ("es", "diariamente hasta el 31 de diciembre"), ("pt", "diariamente até 31 de dezembro"),
      ("ru", "ежедневно до 31 декабря"), ("zh", "每天 直到 12月31日 为止"),
    ] {
      let line = parse("Yoga \(phrase)", languages: [language])
      #expect(line.title == "Yoga", "\(language)")
      #expect(line.recurrence?.freq == .daily, "\(language)")
      #expect(line.recurrence?.until == "2026-12-31", "\(language)")
    }
  }

  @Test("A first deadline and an end can coexist")
  func explicitDeadline() {
    let line = parse("Yoga todos los días para mañana hasta el 31 de diciembre", languages: ["es"])
    #expect(line.title == "Yoga")
    #expect(line.dueDayOffset == 1)
    #expect(line.recurrence?.until == "2026-12-31")
    let by = parse("Yoga jeden Tag bis spätestens morgen", languages: ["de"])
    #expect(by.dueDayOffset == 1)
    #expect(by.recurrence?.until == nil)
    let single = parse("毎日ストレッチ明日までに", languages: ["ja"])
    #expect(single.dueDayOffset == 1)
    #expect(single.recurrence?.until == nil)
  }

  @Test("An explicit date span on a daily repeat starts on the first date")
  func datedSpan() {
    let line = parse("Stretch daily from Dec 30 until Jan 2")
    #expect(line.title == "Stretch")
    #expect(line.recurrence?.until == "2027-01-02")
    #expect(line.resolvedDueDayOffset == 99)
    #expect(line.plannedDayOffset == 99)
    let mondays = parse("Stretch every Monday from Oct 1 until Oct 31")
    #expect(mondays.recurrence?.until == "2026-10-31")
    #expect(mondays.resolvedDueDayOffset == 13)
    #expect(mondays.plannedDayOffset == 13)
    let impossible = "Stretch every Monday from Oct 1 until Oct 3"
    #expect(parse(impossible) == LorvexCaptureParser.plainTitle(impossible))
    let chinese = parse("从12月30日到1月2日每天拉伸", languages: ["zh"])
    #expect(chinese.title == "拉伸")
    #expect(chinese.recurrence?.until == "2027-01-02")
    #expect(chinese.resolvedDueDayOffset == 99)
    let ordinary = parse("Retreat from Dec 30 until Jan 2")
    #expect(ordinary.dueDayOffset == 102)
    #expect(ordinary.plannedDayOffset == 99)
  }

  @MainActor
  @Test("Quick Add saves the first occurrence and stops after the last", arguments: [false, true])
  func savedSeries(mobile: Bool) async throws {
    let core = try await makeSeededInMemoryCore()
    let suite = "repeat-end-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let title = "Stretch before breakfast"
    let line = "\(title) daily until tomorrow"
    if mobile {
      let store = MobileStore(core: core, defaults: defaults)
      await store.refresh()
      store.captureDraft = MobileCaptureDraft(title: line)
      await store.submitCaptureDraft()
      #expect(store.errorMessage == nil)
    } else {
      let store = AppStore(core: core, defaults: defaults)
      await store.refresh()
      #expect(await store.captureLine(line))
    }
    func openTasks() async throws -> [LorvexTask] {
      try await core.listTasks(status: "open", listID: nil, priority: nil, text: title, limit: 10, offset: 0).tasks
    }
    let first = try #require(try await openTasks().first)
    #expect(first.title == title)
    #expect(first.recurrence?.until == seedToday(addingDays: 1))
    #expect(first.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: seedToday()))
    _ = try await core.completeTask(id: first.id)
    let last = try #require(try await openTasks().first)
    #expect(last.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: seedToday(addingDays: 1)))
    _ = try await core.completeTask(id: last.id)
    #expect(try await openTasks().isEmpty)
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
