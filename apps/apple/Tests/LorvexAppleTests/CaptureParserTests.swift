import LorvexCore
import Testing

private let lists = [
  LorvexCaptureParser.ListOption(id: "list-offsite", name: "Offsite 2026"),
  LorvexCaptureParser.ListOption(id: "list-home", name: "Home"),
]

// 2026-09-22 is a Tuesday: weekday 3 in the Gregorian convention.
private func parse(_ text: String) -> LorvexCaptureParse {
  LorvexCaptureParser.parse(text, lists: lists, todayWeekday: 3, languages: ["en"])
}

@Test
func captureParserReadsDayLengthAndList() {
  let result = parse("Call the caterer tomorrow 20 min #offsite2026")
  #expect(result.title == "Call the caterer")
  #expect(result.plannedDayOffset == 1)
  #expect(result.estimatedMinutes == 20)
  #expect(result.listID == "list-offsite")
  #expect(result.listName == "Offsite 2026")
  #expect(result.phrases.map(\.kind) == [.when, .length, .list])
  #expect(result.phrases.map(\.text) == ["tomorrow", "20 min", "#offsite2026"])
}

@Test("Relative clock phrases stay in the title without setting an estimate")
func captureParserKeepsRelativeClockPhrases() {
  for text in [
    "Call in 15 min", "Check in 1h30m", "Call within 2 hours", "Call after half an hour",
    "Call 15 min from now", "Call 2 hours later", "Called 15 min ago",
    "Call in 1 hour and 20 minutes", "Call in 10–15 min", "Call in 10 to 15 min",
  ] {
    let result = parse(text)
    #expect(result.title == text)
    #expect(result.estimatedMinutes == nil)
    #expect(result.startMinutes == nil)
  }
  let mixed = parse("Call tomorrow at noon for 15 min after 2 hours")
  #expect(mixed.title == "Call after 2 hours")
  #expect(mixed.plannedDayOffset == 1)
  #expect(mixed.startMinutes == 12 * 60)
  #expect(mixed.estimatedMinutes == 15)
  #expect(parse("Call in 2 days").plannedDayOffset == 2)
}

@Test
func captureParserPreservesTypedTextWhileMatchingComposedLetters() throws {
  let title = "🧑🏽‍💻 Cafe\u{301}"
  let tomorrow = "man\u{303}ana"
  let tag = "revisio\u{301}n"
  let result = LorvexCaptureParser.parse(
    "\(title) 20 min May 5-3 \(tomorrow) #\(tag)", lists: [], today: "2026-04-01", languages: ["es", "en"])
  #expect(result.plannedDayOffset == 1)
  #expect(result.dueDayOffset == nil)
  #expect(result.estimatedMinutes == 20)
  #expect(result.title.utf8.elementsEqual("\(title) May 5-3".utf8))
  #expect(try #require(result.tags.first).utf8.elementsEqual(tag.utf8))
  #expect(try #require(result.phrases.first { $0.kind == .when }).text.utf8.elementsEqual(tomorrow.utf8))
}

@Test
func captureParserKeepsDetailsInInputOrderAcrossRemovals() {
  let result = parse("Call #first #second tomorrow")
  #expect(result.phrases.map(\.text) == ["#first", "#second", "tomorrow"])
}

@Test
func captureParserLeavesMarksAttachedWhenTrimmingPunctuation() {
  let result = parse("Call tomorrow ,\u{094D}")
  #expect(result.title.utf8.elementsEqual("Call,\u{094D}".utf8))
  #expect(parse("\u{200B}Call tomorrow\u{200B}").title == "Call")
  #expect(parse("tomorrow  \u{09C1}Call").title == "Call")
  let leading = parse("tomorrow ,\u{094D} Call")
  #expect(leading.title.utf8.elementsEqual(",\u{094D} Call".utf8))
}

@Test
func captureParserNeverBuildsDetailsAcrossAnotherDetail() {
  func dated(_ text: String) -> LorvexCaptureParse {
    LorvexCaptureParser.parse(text, lists: lists, today: "2026-05-04", languages: ["en"])
  }
  #expect(dated("Call May 5 #home").plannedDayOffset == 1)
  let date = dated("Call May #home 5")
  #expect(date.title == "Call May 5")
  #expect(date.listID == "list-home")
  #expect(date.plannedDayOffset == nil)
  let repeatLine = parse("Call every #work Monday")
  #expect(repeatLine.recurrence == nil)
  #expect(repeatLine.phrases.map(\.text) == ["#work", "Monday"])
  let deadline = parse("Call by #work tomorrow")
  #expect(deadline.dueDayOffset == nil)
  #expect(deadline.plannedDayOffset == 1)
}

@Test
func captureParserKeepsIndependentPartsOfAWeeklySchedule() {
  for (language, line, pieces) in [
    ("en", "Call Monday at 9am every week", ["Monday", "at 9am", "every week"]),
    ("vi", "Họp thứ Hai lúc 9 giờ sáng hằng tuần", ["thứ Hai", "lúc 9 giờ sáng", "hằng tuần"]),
  ] {
    let result = LorvexCaptureParser.parse(line, lists: [], today: "2026-10-05", languages: [language])
    #expect(result.recurrence == TaskRecurrenceRule(freq: .weekly, byDay: ["MO"]))
    #expect(result.resolvedDueDayOffset == 0)
    #expect(result.resolvedPlannedDayOffset == 0)
    #expect(result.startMinutes == 540)
    #expect(result.phrases.map(\.text) == pieces)
  }
}

@Test
func captureParserKeepsPunctuationAndWordsOutsideTheirTypedPhrases() {
  let dutch = LorvexCaptureParser.parse(
    "Sporten elke di en do om 19:00.", lists: [], today: "2026-10-08", languages: ["nl"])
  #expect(dutch.title == "Sporten.")
  #expect(dutch.recurrence == TaskRecurrenceRule(freq: .weekly, byDay: ["TU", "TH"]))
  #expect(dutch.startMinutes == 19 * 60)
  #expect(dutch.phrases.map(\.text) == ["elke di en do", "om 19:00"])
  let vietnamese = LorvexCaptureParser.parse(
    "Họp 3 giờ 30 ٣phút chiều", lists: [], today: "2026-10-08", languages: ["vi"])
  #expect(vietnamese.title == "Họp chiều")
  #expect(vietnamese.phrases.map(\.text) == ["3 giờ 30", "٣phút"])
  #expect(vietnamese.estimatedMinutes == 3)
}

@Test
func captureParserRequiresTheWholeLastLetterOfAKeyword() {
  for title in ["Call", "Cafe\u{301}"] {
    let word = "tomorrow\u{0338}"
    let result = parse("\(title) \(word) Friday")
    #expect(result.plannedDayOffset == 3)
    #expect(result.title.utf8.elementsEqual("\(title) \(word)".utf8))
    #expect(result.phrases.map(\.text) == ["Friday"])
  }
}

@Test
func captureParserReadsWeekdaysFromTheProvidedLogicalDay() {
  func offset(on day: String) -> Int? {
    LorvexCaptureParser.parse("Prepare slides on Friday", lists: [], today: day, languages: ["en"]).plannedDayOffset
  }
  #expect(offset(on: "2024-02-29") == 1)
  #expect(offset(on: "2024-03-01") == 7)
}

@Test
func captureParserKeepsOriginalTextAcrossLanguageRules() {
  let result = LorvexCaptureParser.parse(
    "整理會議筆記 明天下午三點 20 min #HOME", lists: lists,
    today: "2026-11-30", languages: ["en", "zh-Hant"])
  #expect(result.title == "整理會議筆記")
  #expect(result.plannedDayOffset == 1)
  #expect(result.startMinutes == 900)
  #expect(result.estimatedMinutes == 20)
  #expect(result.listID == "list-home")
  #expect(result.phrases.contains { $0.text == "下午三點" })
}

@Test
func captureParserKeepsTheFirstPhraseOfAKind() {
  let result = parse("Tomorrow prep for friday review")
  #expect(result.plannedDayOffset == 1)
  #expect(result.title == "prep for friday review")
  #expect(parse("Pay rent 30 min then file taxes 2h").estimatedMinutes == 30)
}

@Test
func captureParserReadsDueDayBeforePlannedDay() {
  let result = parse("Send the deck by friday")
  #expect(result.title == "Send the deck")
  #expect(result.dueDayOffset == 3)
  #expect(result.plannedDayOffset == nil)
}

@Test
func captureParserResolvesWeekdays() {
  // A weekday naming today means a week ahead; "next" adds a week.
  #expect(parse("Standup notes tuesday").plannedDayOffset == 7)
  #expect(parse("Standup notes on wed").plannedDayOffset == 1)
  #expect(parse("Standup notes next wed").plannedDayOffset == 8)
  #expect(parse("Plan the trip next week").plannedDayOffset == 7)
  #expect(parse("Plan the trip next week").title == "Plan the trip")
  #expect(parse("Book a table for tomorrow").title == "Book a table")
  #expect(parse("Book a table for tomorrow").plannedDayOffset == 1)
}

@Test
func captureParserReadsHoursAndChineseWords() {
  let hours = parse("Write the review for 1.5h")
  #expect(hours.title == "Write the review")
  #expect(hours.estimatedMinutes == 90)
  let chinese = parse("整理报销 明天 30分钟")
  #expect(chinese.title == "整理报销")
  #expect(chinese.plannedDayOffset == 1)
  #expect(chinese.estimatedMinutes == 30)
}

@Test
func captureParserReadsPriority() {
  #expect(parse("Renew passport !!").priority == .p1)
  #expect(parse("Renew passport !!").title == "Renew passport")
  #expect(parse("Renew passport urgent").priority == .p1)
  #expect(parse("Sort photos low priority").priority == .p3)
  #expect(parse("Sort photos").priority == nil)
}

@Test
func captureParserKeepsUnknownHashWordsAsTags() {
  let result = parse("Buy paint #home #weekend")
  #expect(result.title == "Buy paint")
  #expect(result.listID == "list-home")
  #expect(result.tags == ["weekend"])
}

@Test
func captureParserReadsTagsInEveryScript() {
  // Vowel signs and joiners belong to the word they are in.
  #expect(parse("काम करना #दफ़्तर").tags == ["दफ़्तर"])
  #expect(parse("خرید #می\u{200C}خواهم").tags == ["می\u{200C}خواهم"])
  #expect(parse("ซื้อของ #สวัสดี").tags == ["สวัสดี"])
  #expect(parse("Plan #tag-one, #two").tags == ["tag-one", "two"])
}

@Test
func captureParserMatchesListsIgnoringCaseAndAccents() {
  let options = [LorvexCaptureParser.ListOption(id: "list-tomorrow", name: "Mañana")]
  let result = LorvexCaptureParser.parse("Call the bank #MANANA", lists: options, todayWeekday: 3)
  #expect(result.listID == "list-tomorrow")
  #expect(result.listName == "Mañana")
  #expect(result.tags.isEmpty)
}

@Test
func captureParserMatchesListsIgnoringLetterVariants() {
  let options = [
    LorvexCaptureParser.ListOption(id: "list-lodz", name: "Łódź"),
    LorvexCaptureParser.ListOption(id: "list-street", name: "Straße"),
    LorvexCaptureParser.ListOption(id: "list-light", name: "Işık"),
  ]
  func listID(_ line: String) -> String? {
    LorvexCaptureParser.parse(line, lists: options, todayWeekday: 3).listID
  }
  #expect(listID("Book a hotel #lodz") == "list-lodz")
  #expect(listID("Pay the bill #STRASSE") == "list-street")
  #expect(listID("Buy a lamp #isik") == "list-light")
  #expect(listID("Buy a lamp #krakow") == nil)
}

@Test
func captureParserLeavesOrdinaryWordsInTheTitle() {
  // Words that only look like details inside a title stay put.
  let memo = parse("Read Monday Morning Memo draft")
  #expect(memo.title == "Read Monday Morning Memo draft")
  #expect(memo.plannedDayOffset == nil)
  #expect(parse("Prep the Monday Memo on Monday").plannedDayOffset == 6)
  #expect(parse("Prep the Monday Memo on Monday").title == "Prep the Monday Memo")
  #expect(parse("Call the bank Friday").plannedDayOffset == 3)
  let ladder = parse("Buy a 3 m ladder")
  #expect(ladder.title == "Buy a 3 m ladder")
  #expect(ladder.estimatedMinutes == nil)
  #expect(parse("Stretch 20m").estimatedMinutes == 20)
  let noDetails = parse("Water the plants")
  #expect(noDetails.title == "Water the plants")
  #expect(!noDetails.hasDetails)
}

@Test
func captureParserKeepsADetailsOnlyLineAsTheTitle() {
  let result = parse("tomorrow 20 min")
  #expect(result.title == "tomorrow 20 min")
  #expect(!result.hasDetails)
  #expect(result.plannedDayOffset == nil)
}

@Test
func captureParserReadsALineUpToTheReadLimit() {
  let limit = LorvexCaptureParser.maxReadLength
  let filler = String(repeating: "a", count: limit - " tomorrow".utf16.count)
  let line = filler + " tomorrow"
  #expect(line.utf16.count == limit)
  let result = parse(line)
  #expect(result.title == filler)
  #expect(result.plannedDayOffset == 1)
}

@Test
func captureParserTakesALineBeyondTheReadLimitAsATitleAlone() {
  // A pasted page: no title can be this long, and every pattern would scan all of it.
  let line = String(repeating: "call the caterer tomorrow ", count: 100) + "#work 20 min"
  #expect(line.utf16.count > LorvexCaptureParser.maxReadLength)
  let result = parse(line)
  #expect(result.title == line)
  #expect(!result.hasDetails)
  #expect(result.tags.isEmpty)
  #expect(result.phrases.isEmpty)
  #expect(parse("  " + line + "\n").title == line)
}

@Test
func captureListMatchesAnAliasAndReportsTheShownName() {
  let inbox = LorvexCaptureParser.ListOption(id: "inbox", name: "收件箱", aliases: ["Inbox"])
  let byShownName = LorvexCaptureParser.parse("Call the caterer #收件箱", lists: [inbox], todayWeekday: 3)
  #expect(byShownName.listID == "inbox")
  #expect(byShownName.listName == "收件箱")
  #expect(byShownName.title == "Call the caterer")
  let byStoredName = LorvexCaptureParser.parse("Call the caterer #inbox", lists: [inbox], todayWeekday: 3)
  #expect(byStoredName.listID == "inbox")
  #expect(byStoredName.listName == "收件箱")
}
