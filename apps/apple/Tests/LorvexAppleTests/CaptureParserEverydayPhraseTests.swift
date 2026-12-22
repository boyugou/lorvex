import LorvexCore
import Testing

// 2026-12-21 is a Monday.
private func parse(_ text: String) -> LorvexCaptureParse {
  LorvexCaptureParser.parse(text, lists: [], today: "2026-12-21", languages: ["en", "zh-Hans"])
}

private func weekly(_ days: [String]?, every interval: Int? = nil) -> TaskRecurrenceRule {
  TaskRecurrenceRule(freq: .weekly, interval: interval, byDay: days)
}

private let workweek = ["MO", "TU", "WE", "TH", "FR"]

/// Phrases people write every day that open like a shorter one: each is read
/// whole or left whole, never cut in the middle.
@Suite("Capture parser everyday phrases")
struct CaptureParserEverydayPhraseTests {
  @Test(
    "A repeat names all of its weekdays",
    arguments: [
      ("Gym every Monday, Wednesday, and Friday", "Gym", ["MO", "WE", "FR"], 0),
      ("Gym every Mon/Wed/Fri", "Gym", ["MO", "WE", "FR"], 0),
      ("Standup every Monday to Friday", "Standup", workweek, 0),
      ("Standup every Mon-Fri", "Standup", workweek, 0),
      ("Rest every Friday through Sunday", "Rest", ["SU", "FR", "SA"], 4),
      ("Clean house every weekend", "Clean house", ["SA"], 5),
      ("每周末大扫除", "大扫除", ["SA"], 5),
      ("每周一到周五站会", "站会", workweek, 0),
      ("每周一至五站会", "站会", workweek, 0),
      ("每周一、周三和周五健身", "健身", ["MO", "WE", "FR"], 0),
      ("每周一到三楼开会", "到三楼开会", ["MO"], 0),
      ("每周五一起吃饭", "一起吃饭", ["FR"], 4),
      ("每周日日记", "日记", ["SU"], 6),
      ("每周三一次复盘", "复盘", ["WE"], 2),
    ] as [(String, String, [String], Int)])
  func weekdays(text: String, title: String, days: [String], first: Int) {
    let line = parse(text)
    #expect(line.title == title)
    #expect(line.recurrence == weekly(days))
    #expect(line.recurrenceStartOffset == first)
    #expect(line.plannedDayOffset == nil)
  }

  @Test(
    "A count of times is not a weekday",
    arguments: [
      ("每周一次复盘", "复盘", weekly(nil)),
      ("每周三次健身", "三次健身", weekly(nil)),
      ("每两周一次大扫除", "大扫除", weekly(nil, every: 2)),
      ("两周一次大扫除", "大扫除", weekly(nil, every: 2)),
      ("隔天一次浇花", "浇花", TaskRecurrenceRule(freq: .daily, interval: 2)),
      ("三个月一次体检", "体检", TaskRecurrenceRule(freq: .monthly, interval: 3)),
      ("每周一起吃饭", "一起吃饭", weekly(nil)),
      ("每周一对一会议", "一对一会议", weekly(nil)),
    ] as [(String, String, TaskRecurrenceRule)])
  func counts(text: String, title: String, rule: TaskRecurrenceRule) {
    let line = parse(text)
    #expect(line.title == title)
    #expect(line.recurrence == rule)
    #expect(line.plannedDayOffset == nil)
  }

  @Test("The first and last day of the month repeat there")
  func monthEnds() {
    let last = parse("每月底对账")
    #expect(last.title == "对账")
    #expect(last.recurrence == TaskRecurrenceRule(freq: .monthly, byMonthDay: [-1]))
    #expect(last.recurrenceStartOffset == 10)
    let first = parse("每月初交房租")
    #expect(first.title == "交房租")
    #expect(first.recurrence == TaskRecurrenceRule(freq: .monthly, byMonthDay: [1]))
    #expect(first.recurrenceStartOffset == 11)
    // The midnight that ends the month's last day opens the next month.
    let midnight = parse("每月底晚上12点对账")
    #expect(midnight.recurrence == TaskRecurrenceRule(freq: .monthly, byMonthDay: [1]))
    #expect(midnight.recurrenceStartOffset == 11)
    #expect(parse("每月底薪核对").title == "底薪核对")
  }

  @Test(
    "A repeat within a day is neither a repeat nor a length",
    arguments: [
      "Take pills every 8 hours", "Stretch every 30 minutes", "Look up every half an hour",
      "每2小时喝水", "每隔2小时喝水", "每30分钟休息", "每半小时走动",
    ])
  func withinADay(text: String) {
    #expect(parse(text) == LorvexCaptureParser.plainTitle(text))
  }

  @Test(
    "This week, next week, and the one after, with or without 个",
    arguments: [
      ("这个周三开会", "开会", 2), ("本周末去爬山", "去爬山", 5), ("下周末去露营", "去露营", 12),
      ("下个周三开会", "开会", 9), ("下个星期开会", "开会", 7), ("下下周三开会", "开会", 16),
      ("下下周末露营", "露营", 19), ("下周一起吃饭", "一起吃饭", 7), ("整理下周日程", "整理日程", 7),
      ("下周日去爬山", "去爬山", 13), ("周一起草合同", "起草合同", 7),
    ])
  func weeks(text: String, title: String, offset: Int) {
    let line = parse(text)
    #expect(line.title == title)
    #expect(line.plannedDayOffset == offset)
  }

  @Test(
    "A day of last week, and a word that starts like a weekday, plan nothing",
    arguments: [
      "整理上周五的会议记录", "整理上个周五的记录", "整理上周末的照片", "上个星期三的记录", "看本周天气", "一周三次健身",
    ])
  func leftAlone(text: String) {
    #expect(parse(text) == LorvexCaptureParser.plainTitle(text))
  }

  @Test("A weekday right before a clock or a length does not hide it, nor become one")
  func weekdayBeforeANumber() {
    for text in ["周三三点开会", "周三3点开会"] {
      #expect(parse(text).title == "开会")
      #expect(parse(text).plannedDayOffset == 2)
      #expect(parse(text).startMinutes == 15 * 60)
    }
    #expect(parse("周三三点到五点开会").estimatedMinutes == 120)
    #expect(parse("周三两小时培训").estimatedMinutes == 120)
    let takeout = parse("周三点外卖")
    #expect(takeout.title == "点外卖")
    #expect(takeout.plannedDayOffset == 2)
    #expect(takeout.startMinutes == nil)
    #expect(parse("总结三点建议").startMinutes == nil)
  }

  @Test(
    "A length is read to its end, and a range of lengths is its longer one",
    arguments: [
      ("Workshop 1 hour 30 minutes", "Workshop", 90), ("Workshop 1 hour and 30 minutes", "Workshop", 90),
      ("Workshop for 1 hr 15 min", "Workshop", 75), ("Clean garage 2-3 hours", "Clean garage", 180),
      ("Read 2 to 3 hours", "Read", 180), ("Call 20-30 min", "Call", 30),
      ("开会两个半小时", "开会", 150), ("开会1个半小时", "开会", 90), ("开会1小时30分钟", "开会", 90),
      ("开会一小时三十分钟", "开会", 90), ("开会一小时半", "开会", 90), ("开会三个小时", "开会", 180),
      ("冥想十五分钟", "冥想", 15), ("开会九十分钟", "开会", 90), ("开会2到3小时", "开会", 180),
      ("开会20-30分钟", "开会", 30),
    ])
  func lengths(text: String, title: String, minutes: Int) {
    let line = parse(text)
    #expect(line.title == title)
    #expect(line.estimatedMinutes == minutes)
  }

  @Test(
    "A number that is no length stays in the title",
    arguments: ["Swim 400m", "准备两三个小时", "复习第三小时", "十五分钟后出发", "三小时内回复"])
  func noLength(text: String) {
    #expect(parse(text) == LorvexCaptureParser.plainTitle(text))
  }

  @Test("Before a day, and due on a day, make it the due day")
  func dueLeads() {
    for text in ["Finish report before Friday", "Finish report due on Friday"] {
      #expect(parse(text).title == "Finish report")
      #expect(parse(text).dueDayOffset == 4)
      #expect(parse(text).plannedDayOffset == nil)
    }
    #expect(parse("Finish report before next Friday").dueDayOffset == 11)
    let clock = parse("Finish report before Friday at 5pm")
    #expect(clock.title == "Finish report at 5pm")
    #expect(clock.startMinutes == nil)
    #expect(parse("Pack the night before Oct 5").dueDayOffset == nil)
    #expect(parse("Eat before today's meeting").title == "Eat before today's meeting")
  }

  @Test(
    "A Chinese word that begins like a day, a time or a repeat is read whole",
    arguments: [
      ("整理下个周期的目标", "整理下个周期的目标", nil, nil), ("筹备下个周年纪念", "筹备下个周年纪念", nil, nil),
      ("下周期末考试", "期末考试", 7, nil), ("下周年会彩排", "年会彩排", 7, nil),
      ("下周日志愿活动", "志愿活动", 13, nil), ("周日程序员聚会", "程序员聚会", 6, nil),
      ("写下周日志", "写日志", 7, nil), ("线上周五例会", "线上例会", 4, nil), ("上周五的账单", "上周五的账单", nil, nil),
      ("明天下午3点反馈会", "反馈会", 1, 15 * 60), ("上午10点意见征集会", "意见征集会", nil, 10 * 60),
      ("写3点建议", "写3点建议", nil, nil),
    ] as [(String, String, Int?, Int?)])
  func chineseWordsKeptWhole(text: String, title: String, planned: Int?, start: Int?) {
    let line = parse(text)
    #expect(line.title == title)
    #expect(line.plannedDayOffset == planned)
    #expect(line.startMinutes == start)
    #expect(line.recurrence == nil)
  }

  @Test("一次性 pays at once, and a date before 一次 is no interval")
  func chineseOnceIsNotAlwaysARepeat() {
    let yearly = parse("每年一次性缴物业费")
    #expect(yearly.title == "一次性缴物业费")
    #expect(yearly.recurrence?.freq == .yearly)
    let payment = parse("10月5日一次性付清尾款")
    #expect(payment.title == "一次性付清尾款")
    #expect(payment.recurrence == nil)
    #expect(payment.plannedDayOffset == 288)
    #expect(parse("5月3日一次家访").recurrence == nil)
    #expect(parse("浇花三天一次").recurrence?.interval == 3)
  }
}
