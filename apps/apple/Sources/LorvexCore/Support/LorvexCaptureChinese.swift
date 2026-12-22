import Foundation

extension LorvexCaptureVocabulary {
  /// Chinese, in Simplified or Traditional characters. Words need no
  /// boundary, since Chinese is written without spaces ("明天开会" plans "开会"
  /// for tomorrow). The patterns are written in Simplified characters and read
  /// the line through ``simplifiedForMatching(_:)``, so "後天", "下週三",
  /// "30分鐘", "兩個鐘頭", and "從5月3日到5月5日" are recognized as well.
  ///
  /// - Day: 今天, 今晚, 明天, 明晚, 后天, 大后天, 周三 / 星期三 / 礼拜三 and
  ///   周末 (with 这 / 本 / 下 / 下下, maybe with 个), 下周, 下下周, 3天后; a
  ///   date: 10月5日, 10月5号,
  ///   2026年10月5日, 5号. A date without a year that has passed this year
  ///   means next year's; "5号" means the coming 5th, unless a thing numbered
  ///   that way follows it (5号楼, 2号线, 3号会议室, 5号电池), which stays in
  ///   the title. A weekday alone means the next such day, a full week ahead
  ///   when it names today; with 这 or 本 it is this week's, with 下 next
  ///   week's, weeks starting on Monday. A day of last week (上周五, 上个周末)
  ///   plans nothing. A word that only starts like a weekday stays whole:
  ///   下周一起, 本周天气, 下周日程. 今晚 and 明晚 are evenings, so
  ///   "今晚8点" is 8 PM.
  /// - Date range: 5月3日到5日, 5月3日至5日, 5月3日-5日, 5月3日到5月5日,
  ///   5月3号到5号, 5月30日到6月2日, 2026年12月30日到2027年1月2日, each maybe after
  ///   从 or 自, with 到, 至, a dash, or a tilde between the sides. The first
  ///   day is the planned day and the last the due day, so another day phrase
  ///   stays in the title. A day alone after the first date ("5日") takes its
  ///   month; the end must be after the start ("5月5日到3日" stays in the
  ///   title whole), and an end in an earlier month falls in the next year. A
  ///   range of days of the month alone is read only in 号: "3号到5号" counts,
  ///   "3日到5日" does not, since a lone 日 is not a date here. A range may
  ///   end in 前 or 之前 ("5月3日到5日前").
  /// - Repeat: 每天, 每日, 每隔一天, 每3天, 每周, 每两周, 每周一, 每周一三五,
  ///   每周一、周三, 每周一到周五, 每周末 (on its Saturday), 每个工作日, 每月,
  ///   每月5号, 每月初, 每月底, 每年, 两周一次, 隔天一次. 一次 goes with the
  ///   repeat it follows; another count stays in the title, since a task
  ///   repeats once at a time ("每周三次健身" repeats weekly as "三次健身").
  ///   每2小时 is no repeat a task can have and no length, so it stays too.
  /// - Repeat end: 直到, 一直到, 截至, or 截止到 before a day, on a line that
  ///   names a repeat ("每周一直到12月31日"), maybe with 为止 or 止 after it. The
  ///   day is the repeat's last possible occurrence and plans nothing.
  /// - Due: a day before 前 or 之前 ("周五前"), or before a clock that ends in
  ///   前 ("周五下午5点前"), whose clock stays in the title. A clock that ends
  ///   in 前 or 之前 is a deadline and names no start time ("下午3点前提交报告"
  ///   stays whole); the 前 of 前往, 前天, 前面, and the like is no deadline
  ///   word. A length counted from now ("30分钟后", "半小时以后", "2小时内",
  ///   "再过半小时") is no length and stays in the title.
  /// - Time: 下午3点, 晚上8点半, 三点一刻, 9点20分, 下午3:30, 15：30. A time with no
  ///   part of the day from 1 to 6 o'clock is the afternoon. The night of a
  ///   day (晚上, 半夜, 午夜) runs past midnight: 6 to 11 o'clock is that
  ///   evening, while 12 o'clock is the midnight that ends the day and 1 to 5
  ///   o'clock the small hours after it, both on the next day. "第三点" and
  ///   "一点" alone ("a little") are not times. A range (下午3点到5点, 3点-4点半,
  ///   下午3-5点, 晚上11点到1点) also sets the length.
  /// - Length: 30分钟, 十五分钟, 2小时, 三个小时, 2个钟头, 半小时, 半个钟头,
  ///   两个半小时, 1小时30分钟; 2到3小时 is the longer of the two.
  /// - Priority: 紧急, not after 不.
  static let chinese = LorvexCaptureVocabulary(
    readingForm: simplifiedForMatching,
    priority: [Rule(pattern: #"(?<!不)紧急"#) { _ in .p1 }],
    dateRange: [Rule(pattern: chineseDateRangePattern, read: chineseDateRange)],
    keptInTitle: [
      Rule(pattern: chineseRelativeOffsetPattern) { _ in true },
      Rule(pattern: "每隔?\\s*(?:\(chineseAmountPattern))") { _ in true },
      Rule(pattern: chineseDeadlineClockPattern) { _ in true },
    ],
    length: [Rule(pattern: chineseLengthPattern, read: chineseLength)],
    time: [
      Rule(pattern: chineseRangePattern, read: chineseRange),
      Rule(pattern: chineseTimePattern, read: chineseTime),
    ],
    repeats: [
      Rule(pattern: #"每个?工作日"#) { _ in workdays },
      Rule(pattern: "每(隔)?\(chineseCount)?个?周末") { match in
        chineseInterval(match).map { weekly(every: $0, on: [6]) }
      },
      Rule(
        pattern:
          "每(隔)?\(chineseCount)?个?\(chineseWeek)(?!末)(?:(\(chineseWeekdayRange))|(\(chineseWeekdayList)))?\(chineseOnce)?",
        read: chineseWeeklyRepeat),
      Rule(
        pattern: "每(隔)?\(chineseCount)?个?月(?:(\\d{1,2})[日号]|(底(?![薪层线稿])|末|最后一天)|(初(?![中级次])))?\(chineseOnce)?",
        read: chineseMonthlyRepeat),
      Rule(pattern: "每(隔)?\(chineseCount)?个?(天|日|年)\(chineseOnce)?", read: chineseDailyRepeat),
      Rule(
        pattern:
          "(?<![第每上下这本月\\d\(chineseDigits)])(?:(隔)\(chineseCount)?|(?:(?!隔))\(chineseCount))个?(周|星期|礼拜|月|天|日|年)\(chineseOnce)",
        read: chineseCountedRepeat),
    ],
    repeatEnd: [Rule(pattern: #"(?:直到|一直到|截至|截止到?)\s*(\#(chineseDayPattern))(?:\s*(?:为止|止))?"#, read: chineseDue)],
    due: [
      Rule(pattern: #"(\#(chineseDayPattern))(?:之前|前)"#, read: chineseDue),
      // The day before a deadline's clock ("周五下午5点前"): the day is the due
      // day, and the clock stays in the title.
      Rule(pattern: #"(\#(chineseDayPattern))(?=\#(chineseDeadlineClockPattern))"#, read: chineseDue),
    ],
    when: [Rule(pattern: #"(\#(chineseDayPattern))"#, read: chineseWhen)])

  // MARK: - Traditional characters

  /// The Traditional characters the Chinese vocabulary uses, each with its
  /// Simplified form. Both sides of every pair are one UTF-16 unit.
  private static let simplifiedForms: [Character: Character] = [
    "後": "后", "週": "周", "這": "这", "禮": "礼", "點": "点", "鐘": "钟",
    "時": "时", "個": "个", "兩": "两", "緊": "紧", "號": "号", "頭": "头", "從": "从",
    "樓": "楼", "棟": "栋", "館": "馆", "廳": "厅", "櫃": "柜", "會": "会", "議": "议",
    "間": "间", "車": "车", "廂": "厢", "臺": "台", "電": "电", "線": "线", "門": "门",
    "診": "诊", "長": "长",
  ]

  /// `text` with each Traditional character of ``simplifiedForms`` replaced by
  /// its Simplified form, so the patterns, written in Simplified characters,
  /// read both scripts. Every replacement keeps the UTF-16 length, so a match
  /// range in the result is the same range in `text`.
  static func simplifiedForMatching(_ text: String) -> String {
    String(text.map { simplifiedForms[$0] ?? $0 })
  }

  // MARK: - Length

  private static let chineseDigits = "一两二三四五六七八九十"

  /// Where a number may start: not inside a longer one or after 第, and not on
  /// the weekday of 周三, though right after it ("周三3点", "周三两小时").
  private static let chineseNumberStart =
    "(?:(?<![第\\p{Latin}\\p{N}.\(chineseDigits)])(?<!\(chineseWeek))|(?<=\(chineseWeek)[一二三四五六]))"

  private static let chineseAmount = "(\\d+(?:\\.\\d+)?|[\(chineseDigits)]{1,3})"

  /// Groups: 1 the hours, 2 a half of "两个半小时" or 3 of "一小时半", 4 the
  /// minutes after them; 5 minutes alone; 6 half an hour.
  private static let chineseAmountPattern =
    "\(chineseAmount)\\s*个?(半)?(?:小时|钟头)(?:(半)(?![程决价年天])|\\s*[零又]?\\s*(\\d{1,2}|[\(chineseDigits)]{1,3})分钟?)?"
    + "|\(chineseAmount)\\s*分钟|(半)个?(?:小时|钟头)"

  /// ``chineseAmountPattern``, maybe after the lower end of a range ("2到3小时").
  private static let chineseLengthPattern =
    "\(chineseNumberStart)(?:(?:\\d+(?:\\.\\d+)?\\s*[-–—~～到至]|[\(chineseDigits)]{1,2}[到至])\\s*)?(?:\(chineseAmountPattern))"

  private static func chineseLength(_ match: Match) -> Int? {
    if match.group(6) != nil { return 30 }
    if let minutes = match.group(5) { return chineseAmount(minutes).flatMap { taskLength(minutes: Int($0.rounded())) } }
    guard var hours = match.group(1).flatMap(chineseAmount) else { return nil }
    if match.group(2) != nil || match.group(3) != nil { hours += 0.5 }
    if let rest = match.group(4) {
      guard let minutes = chineseAmount(rest) else { return nil }
      hours += minutes / 60
    }
    return taskLength(minutes: Int((hours * 60).rounded()))
  }

  private static func chineseAmount(_ text: String) -> Double? {
    boundedDecimal(text) ?? hanCount(text).map(Double.init)
  }

  /// A length counted from now ("30分钟后", "2小时之后", "半小时以后", "2小时内",
  /// "再过半小时"), or from an event ("起飞2小时前", "饭后30分钟", "提前10分钟"): a
  /// clock offset has no start time and no length, so its whole phrase stays in
  /// the title.
  private static let chineseRelativeOffsetPattern =
    "再?过\\s*(?:\(chineseAmountPattern))|\(chineseNumberStart)(?:\(chineseAmountPattern))\\s*(?:[之以][前后]|后|内|\(chineseBefore))"
    + "|(?:提前|提早|推迟|延后|延迟|延长|(?:饭|餐|睡|课|会|班|学|起床|出发|起飞|开始|结束)[之以]?[前后])\\s*(?:\(chineseAmountPattern))"

  /// 前 as "before". The 前 of 前往, 前天, 前面 and the like is another word.
  private static let chineseBefore = "前(?![往天年面后进线排夕列辈任期景台途方])"

  /// A clock time that ends in 前 or 之前 ("下午3点前", "3点半之前", "15:30前"),
  /// which is a deadline and names no start time. A clock that ends a range
  /// ("下午3点到5点前") is left to the range.
  private static let chineseDeadlineClockPattern: String = {
    let rangeSigns = #"[到至~～\-–—]"#
    let clock = #"(?:\#(chineseTimePattern)|(?<![\d:：])\d{1,2}[:：]\d{2}(?![\d:：]))"#
    return #"(?<!\#(rangeSigns))(?<!\#(rangeSigns)\#(chineseDayPart))\#(clock)(?:之前|\#(chineseBefore))"#
  }()

  // MARK: - Time

  /// 下午3点, 晚上8点半, 三点一刻, 9点20分, 下午3:30, 15：30. Groups: 1 part of day,
  /// 2 hour, 3 half, 4 quarter, 5 minute; 6, 7, and 8 the part of day, hour,
  /// and minute of a colon time; 10 and 11 the hour and minute of a time with
  /// a full-width colon and no part of day. "第三点" and "一点" alone ("a
  /// little") are not times, and neither are the points of "三点建议", unless a
  /// part of the day says so ("下午3点反馈会").
  private static let chineseTimePattern =
    #"\#(chineseDayPart)?\#(chineseNumberStart)(\d{1,2}|[一二两三四五六七八九十]{1,3})点(?:(?<=(?:\#(chineseDayPartWords))(?:\d{1,2}|[一二两三四五六七八九十]{1,3})点)|(?!\#(chineseCountedPoints)))钟?(?:(半)|(一刻|三刻)|(\d{1,2}|[零一二三四五六七八九十]{1,3})分?)?|\#(chineseDayPart)(?<![\d:：])(\d{1,2})[:：](\d{2})(?![\d:：])|(?<![\d:：])()(\d{1,2})[：](\d{2})(?![\d:：])"#

  /// What makes 三点 three points and not three o'clock.
  private static let chineseCountedPoints = "建议|意见|原因|理由|要求|想法|体会|感想|反馈|问题|结论|心得|启示|收获|注意"

  private static let chineseDayPartWords = "凌晨|早上|早晨|上午|中午|下午|傍晚|晚上|半夜|午夜"
  private static let chineseDayPart = "(\(chineseDayPartWords))"

  private static func chineseTime(_ match: Match) -> ClockTime? {
    chineseClock(match, readsBareOne: false)
  }

  /// The time a match of ``chineseTimePattern`` names. "一点" with no part of
  /// the day or minutes is one o'clock only when `readsBareOne` is true, as
  /// on a side of a range ("一点到两点"); alone it means "a little".
  private static func chineseClock(_ match: Match, readsBareOne: Bool) -> ClockTime? {
    let hourText: String
    var hour: Int
    var minute = 0
    let part: String?
    if let colonHour = match.group(7) ?? match.group(10), let value = number(colonHour),
      let minuteValue = (match.group(8) ?? match.group(11)).flatMap(number)
    {
      hourText = colonHour
      hour = value
      minute = minuteValue
      part = match.group(6)
    } else {
      guard let text = match.group(2), let value = number(text) ?? hanNumber(text) else { return nil }
      hourText = text
      hour = value
      part = match.group(1)
      if match.group(3) != nil {
        minute = 30
      } else if let quarter = match.group(4) {
        minute = quarter == "一刻" ? 15 : 45
      } else if let text = match.group(5) {
        guard let value = number(text) ?? hanNumber(text) else { return nil }
        minute = value
      } else if part == nil, text == "一", !readsBareOne {
        return nil
      }
    }
    guard (0...24).contains(hour), (0...59).contains(minute) else { return nil }
    guard let part, !part.isEmpty else {
      return bareTime(hour: hour, minute: minute, hasLeadingZero: startsWithZero(hourText))
    }
    switch part {
    case "凌晨", "早上", "早晨", "上午": if hour == 12 { hour = 0 }
    case "中午": if hour < 11 { hour += 12 }
    case "晚上", "半夜", "午夜": return nightTime(hour: hour, minute: minute)
    default: if hour < 12 { hour += 12 }
    }
    guard hour < 24 else { return nil }
    return ClockTime(minutes: hour * 60 + minute)
  }

  // MARK: - Time range

  /// 下午3点到5点, 3点-4点半, 下午3-5点, 15:00～16:30: a start, then 到, 至, a dash,
  /// or a tilde, then an end written with 点 or a colon. Groups: 1 the start,
  /// 2 the end.
  private static var chineseRangePattern: String {
    let hour = "\(chineseNumberStart)(?:\\d{1,2}|[一二两三四五六七八九十]{1,3})"
    let clock =
      "\(hour)点钟?(?:半|一刻|三刻|(?:\\d{1,2}|[零一二三四五六七八九十]{1,3})分?)?|(?<![\\d:：])\\d{1,2}[:：]\\d{2}(?![\\d:：])"
    let part = "(?:\(chineseDayPartWords))"
    return "(\(part)?(?:\(clock)|\(hour)))\\s*(?:到|至|-|–|—|~|～)\\s*(\(part)?(?:\(clock)))\(noMeridiemAfter)"
  }

  private static func chineseRange(_ match: Match) -> ClockTime? {
    guard let start = match.group(1).flatMap({ chineseRangeSideTime($0, in: match) }),
      let end = match.group(2).flatMap({ chineseRangeSideTime($0, in: match) })
    else { return nil }
    return timeRange(from: start, to: end)
  }

  /// One side of a range: a clock time ("下午3点", "5点半", "15:30"), or a
  /// start hour written without 点 ("下午3" of "下午3-5点").
  private static func chineseRangeSideTime(_ text: String, in match: Match) -> ClockTime? {
    let read = { (side: Match) in chineseClock(side, readsBareOne: true) }
    return wholeTime(text, pattern: chineseTimePattern, in: match, read: read)
      ?? wholeTime(text + "点", pattern: chineseTimePattern, in: match, read: read)
      ?? colonTime(text)
  }

  // MARK: - Date range

  /// 5月3日到5日, 5月3日至5月5日, 5月3日-5日, 从5月3日到5月5日, 3号到5号: a date, then 到,
  /// 至, a dash, or a tilde, then a date or a day alone ("5日"), maybe after 从
  /// or 自 and before 前 or 之前. Days of the month alone are read only in 号,
  /// as the day rules read them. Groups: 1 the start and 2 the end of a
  /// range of dates; 3 the start and 4 the end of a range of days of the month.
  private static var chineseDateRangePattern: String {
    let date = #"(?:\d{4}年)?\d{1,2}月\d{1,2}[日号]"#
    let day = #"(?<![\d月])\d{1,2}(?:日|号\#(chineseNoNumberedThingAfter))"#
    let lone = #"(?<![\d月年])\d{1,2}号"#
    let connector = #"\s*(?:到|至|-|–|—|~|～|〜)\s*"#
    return #"(?:[从自]\s*)?(?:(\#(date))\#(connector)(\#(date)|\#(day))|(\#(lone))\#(connector)(\#(day)))(?:之前|前)?"#
  }

  private static func chineseDateRange(_ match: Match) -> DayRangeReading? {
    guard let startText = match.group(1) ?? match.group(3), let endText = match.group(2) ?? match.group(4),
      let start = chineseRangeDate(startText), let end = chineseRangeDate(endText)
    else { return nil }
    let phrase = match.group(0) ?? ""
    let limit = (phrase.hasPrefix("从") || phrase.hasPrefix("自")) && (phrase.contains("到") || phrase.contains("至"))
    return dayRangeReading(from: start, to: end, today: match.today, boundsRepeat: limit)
  }

  /// A side of a date range: a date ("5月3日", "5月3号"), or a day alone ("5日",
  /// "3号"), which has no month.
  private static func chineseRangeDate(_ text: String) -> ExplicitDate? {
    if let date = chineseDate(text) { return date }
    guard let match = text.wholeMatch(of: /(\d{1,2})[日号]/), let day = number(match.output.1) else { return nil }
    return ExplicitDate(day: day)
  }

  // MARK: - Repeat

  /// The interval a repeat names: 每两周 is 2, 每隔一周 is 2 (one skipped), 每周
  /// is nil (every one); nil when the count is unreadable or over 99.
  /// Groups: 1 隔, 2 count.
  private static func chineseInterval(_ match: Match) -> Int?? {
    var count = 1
    if let text = match.group(2) {
      guard let value = number(text) ?? hanNumber(text), value > 0 else { return nil }
      count = value
    }
    if match.group(1) != nil { count += 1 }
    guard count <= 99 else { return nil }
    return .some(count == 1 ? nil : count)
  }

  private static let chineseCount = "(\\d{1,2}|[\(chineseDigits)]{1,2})"
  /// 一次, not the 一次性 of paying "all at once".
  private static let chineseOnce = "(?:(?:一次|1次)(?!性))"
  private static let chineseWeek = "(?:周|星期|礼拜)"

  /// The weekday characters, each where it does not open another word: 一起
  /// (though 起草 and 起飞 follow a Monday), 一次, 一对一; 日程 (though 程序 follows a Sunday), 日志 (though 志愿 does); 天气.
  private static let chineseMonday = "一(?!起(?![草飞床跑步诉航])|次|对一)"
  private static let chineseSunday = "日(?!程(?!序)|志(?!愿))|天(?!气)"
  private static let chineseWeekdayPattern = "(?:\(chineseMonday)|[二三四五六]|\(chineseSunday))"

  /// Weekdays written together, in the order of the week ("一三五", "六日").
  /// Another order is no list, so "每周五一对一" is a Friday.
  private static let chineseWeekdayRun =
    "(?=\(chineseWeekdayPattern))(?>(?:\(chineseMonday))?二?三?四?五?六?(?:\(chineseSunday))?)"

  /// "一", "一三五", "一、三、五", "一、周三和周五", not the count of "三次".
  private static let chineseWeekdayList =
    "\(chineseWeekdayRun)(?:(?:[、,，和及]\(chineseWeek)?|\(chineseWeek))\(chineseWeekdayRun))*(?!次)"

  /// "一到周五", "一至五", not "一到三楼".
  private static let chineseWeekdayRange =
    "\(chineseWeekdayPattern)[到至\\-–—~～](?:\(chineseWeek)\(chineseWeekdayPattern)|\(chineseWeekdayPattern)(?![\\p{N}\(chineseDigits)楼点号个次层期院校区]))"

  /// 每周, 每两周, 每周一到周五, 每周一三五. Groups: 3 a range of weekdays, 4 a
  /// list of them.
  private static func chineseWeeklyRepeat(_ match: Match) -> Repeat? {
    guard let interval = chineseInterval(match) else { return nil }
    if let range = match.group(3), let first = range.first.flatMap(chineseWeekday),
      let last = range.last.flatMap(chineseWeekday)
    {
      return weekly(every: interval, on: weekdays(from: first, through: last))
    }
    return weekly(every: interval, on: (match.group(4) ?? "").compactMap(chineseWeekday))
  }

  /// 每月, 每两个月, 每月5号, 每月底, 每月初. Groups: 3 the day of the month, 4 its
  /// end, 5 its start.
  private static func chineseMonthlyRepeat(_ match: Match) -> Repeat? {
    guard let interval = chineseInterval(match) else { return nil }
    if match.group(4) != nil { return monthly(every: interval, on: lastDayOfMonth) }
    return monthly(every: interval, on: match.group(5) == nil ? match.group(3).flatMap(number) : 1)
  }

  /// 两周一次, 三天一次, 一年一次, 隔天一次. Groups: 1 隔 and 2 its count; 3 a
  /// count alone; 4 the unit.
  private static func chineseCountedRepeat(_ match: Match) -> Repeat? {
    guard let count = (match.group(2) ?? match.group(3)).map({ number($0) ?? hanNumber($0) }) ?? 1,
      let unit = match.group(4)
    else { return nil }
    let interval = match.group(1) == nil ? count : count + 1
    guard (1...99).contains(interval) else { return nil }
    let every = interval == 1 ? nil : interval
    switch unit {
    case "天", "日": return Repeat(rule: TaskRecurrenceRule(freq: .daily, interval: every))
    case "月": return monthly(every: every, on: nil)
    case "年": return Repeat(rule: TaskRecurrenceRule(freq: .yearly, interval: every))
    default: return weekly(every: every, on: [])
    }
  }

  /// 每天, 每日, 每3天, 每年. Group 3: the unit.
  private static func chineseDailyRepeat(_ match: Match) -> Repeat? {
    guard let interval = chineseInterval(match), let unit = match.group(3) else { return nil }
    return Repeat(rule: TaskRecurrenceRule(freq: unit == "年" ? .yearly : .daily, interval: interval))
  }

  // MARK: - Days

  /// Which week a weekday or 周末 is in, after nothing that makes it a repeat,
  /// a day of last week (though 线上 is "online"), or a count of weeks
  /// ("一周三次").
  private static let chineseWhichWeek =
    "(?<![每\\d\(chineseDigits)])(?<!(?<!线)上)(?<![每上]个)(?:这个?|本|下下?个?)?"

  /// The days. Weekday characters: 一 … 六, and 日 / 天 for Sunday.
  private static let chineseDayPattern =
    #"(?:\d{4}年)?\d{1,2}月\d{1,2}[日号]|\d{1,2}月\d{1,2}(?![\d点:：])|(?<!\d)\d{1,2}号\#(chineseNoNumberedThingAfter)|大后天|后天|今天|今晚|明天|明晚|\#(chineseWhichWeek)(?:周末|\#(chineseWeek)\#(chineseWeekdayPattern)(?!次))|下下?个?\#(chineseWeek)\#(chineseNoCycleAfter)|\d{1,3}天后"#

  /// What may not follow 下周 for it to be next week: the 期 of 周期 (a cycle,
  /// though 期末 and 期中 may follow) and the 年 of 周年 (an anniversary).
  private static let chineseNoCycleAfter = "(?!期(?![末中])|年(?:纪念|庆))"

  /// What may not follow a number written with 号 for the number to be a day
  /// of the month: a thing numbered that way, as in 5号楼 (building 5), 2号线
  /// (line 2), 3号会议室 (room 3), or 5号电池 (AA batteries). 线上 and 线下
  /// (online, offline), 门诊 (a clinic), and 院长 (a dean) may follow a date.
  private static let chineseNoNumberedThingAfter =
    #"(?!楼|栋|馆|厅|柜|床|会议室|教室|房间|病房|窗口|车厢|站台|公路|电池|院(?!长)|线(?![上下])|门(?!诊))"#

  private static func chineseDue(_ match: Match) -> Day? {
    match.group(1)
      .flatMap { chineseDayOffset($0, todayWeekday: match.todayWeekday, today: match.today) }
      .map { Day(offset: $0) }
  }

  private static func chineseWhen(_ match: Match) -> Day? {
    guard let word = match.group(1),
      let offset = chineseDayOffset(word, todayWeekday: match.todayWeekday, today: match.today)
    else { return nil }
    return Day(offset: offset, isEvening: word == "今晚" || word == "明晚")
  }

  /// The weekday character's index, 0 = Sunday.
  private static func chineseWeekday(_ character: Character) -> Int? {
    ["日": 0, "天": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6][character]
  }

  private static func chineseDayOffset(_ word: String, todayWeekday: Int, today: Date?) -> Int? {
    if let date = chineseDate(word) {
      guard let today else { return nil }
      return offset(to: date, from: today)
    }
    switch word {
    case "今天", "今晚": return 0
    case "明天", "明晚": return 1
    case "后天": return 2
    case "大后天": return 3
    default: break
    }
    if let days = word.firstMatch(of: /(\d{1,3})天后/)?.output.1, let count = number(days) {
      return count
    }
    let weeksAhead = word.prefix { $0 == "下" }.count
    if word.hasSuffix("周末") {
      return weeksAhead == 0
        ? weekendOffset(todayWeekday: todayWeekday)
        : nextWeekOffset(6, todayWeekday: todayWeekday) + 7 * (weeksAhead - 1)
    }
    guard let last = word.last, let weekday = chineseWeekday(last) else {
      return weeksAhead > 0 ? 7 * weeksAhead : nil
    }
    if weeksAhead > 0 { return nextWeekOffset(weekday, todayWeekday: todayWeekday) + 7 * (weeksAhead - 1) }
    if word.hasPrefix("这") || word.hasPrefix("本") { return weekdayDelta(weekday, todayWeekday: todayWeekday) }
    return comingWeekdayOffset(weekday, todayWeekday: todayWeekday)
  }

  /// 2026年10月5日, 10月5号, 10月5, or 5号.
  private static func chineseDate(_ word: String) -> ExplicitDate? {
    if let match = word.wholeMatch(of: /(?:(\d{4})年)?(\d{1,2})月(\d{1,2})[日号]?/) {
      return ExplicitDate(
        year: match.output.1.flatMap(number), month: number(match.output.2), day: number(match.output.3) ?? 0)
    }
    if let match = word.wholeMatch(of: /(\d{1,2})号/) {
      return ExplicitDate(year: nil, month: nil, day: number(match.output.1) ?? 0)
    }
    return nil
  }
}
