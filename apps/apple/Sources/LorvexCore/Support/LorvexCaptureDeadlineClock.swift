import Foundation

/// A clock time written as a bound ("antes de las 15:00", "15時までに") says
/// when something ends or may begin at the earliest, and a task's time is
/// neither. The phrase stays in the title whole, so no rule reads the clock out
/// of it and leaves "antes de las" behind.
///
/// Each pattern also steps over a time range ("de 14h à 16h"), whose end reads
/// like a bound. Only a bound fills one of the first two groups.
extension LorvexCaptureVocabulary {
  static func keepsBoundClock(_ pattern: String) -> Rule<Bool> {
    Rule(pattern: pattern) { $0.group(1) == nil && $0.group(2) == nil ? nil : true }
  }

  /// Keeps the clock written after a due day in the title: "até amanhã às 15h"
  /// is due tomorrow and names no time to start. `dueDay` is the day with the
  /// word that makes it the due day, and `lead` what may stand between them.
  /// On a line that repeats, the clock is the time of each occurrence, and
  /// `range` is a time range, which names a time to start after a due day too.
  private static func keepsDueDayClock(
    _ clock: String, lead: String, steppingOver range: String, after dueDay: String,
    unlessRepeating repeats: @escaping @Sendable () -> [Rule<Repeat>]
  ) -> Rule<Bool> {
    let endsWithDueDay = LorvexCapturePatterns.regex(#"\#(latinStart)(?:\#(dueDay))\s*,?\s*$"#)
    return Rule(
      pattern: #"(?:\#(range))|\#(latinStart)(?:(?:\#(lead))\s+)?(\#(clock))"# + boundClockEnd
    ) { match in
      let before = textBefore(match)
      guard match.group(match.result.numberOfRanges - 1) != nil,
        endsWithDueDay?.firstMatch(in: before, range: NSRange(before.startIndex..., in: before)) != nil
      else { return nil }
      let line = NSRange(match.source.startIndex..., in: match.source)
      return repeats().contains { $0.expression?.firstMatch(in: match.source, range: line) != nil } ? nil : true
    }
  }

  /// What may follow the clock: no letter, digit, or colon, and no decimal
  /// fraction.
  private static let boundClockEnd = #"(?![\p{Latin}\p{N}:]|[.,]\p{N})"#

  private static let colonClock = #"(?<![\p{N}:.,])\d{1,2}[:：]\d{2}"#

  // MARK: - Spanish

  /// "antes de las 15:00", "para las 3 de la tarde", "hasta el mediodía",
  /// "después de las 15 h", "a las 17:00 a más tardar". A bare hour ("antes de
  /// las 3") is no time to any rule and needs none here.
  static let spanishBoundClockPattern: String = {
    let lead =
      #"antes\s+del?|despues\s+del?|pasadas|hasta|para|a\s+mas\s+tardar(?:\s+a)?|no\s+mas\s+tarde\s+del?"#
    return
      #"\#(latinStart)(?:(\#(lead))\s+\#(spanishBoundClock)|a\s+\#(spanishBoundClock)\s+(a\s+mas\s+tardar|como\s+maximo))"#
      + boundClockEnd + "|\(spanishFromToPattern)|\(spanishBetweenPattern)"
  }()

  /// "antes del viernes a las 15:00". "Para" often names the day of an
  /// appointment ("mesa para mañana a las 21:00"), whose clock is its start.
  static let spanishDueDayClock: Rule<Bool> = keepsDueDayClock(
    spanishBoundClock, lead: "a", steppingOver: "\(spanishFromToPattern)|\(spanishBetweenPattern)",
    after:
      #"(?:antes\s+del?|hasta|vence|vencimiento|fecha\s+limite|plazo|limite|a\s+mas\s+tardar|no\s+mas\s+tarde\s+del?)(?:\s*:\s*|\s+)(?:el\s+)?(?:\#(spanishDayPattern))"#,
    unlessRepeating: { spanish.repeats })

  private static let spanishBoundClock: String = {
    let part = #"(?:\s+(?:de|por|en)\s+la\s+(?:manana|tarde|noche|madrugada)|\s*[ap]\.?\s?m\.?)"#
    let unit = #"\s*(?:horas?|hrs?|hs|h)"#
    let half = #"(?:\s+y\s+(?:media|cuarto)|\s+menos\s+cuarto)?"#
    return
      #"(?:(?:las?\s+)?(?:\#(colonClock)(?:\#(unit))?\#(part)?|(?:\#(spanishHourWord))\#(half)\#(part))"#
      + #"|las?\s+(?:\d{1,2}\.\d{2}\#(part)?|(?:\#(spanishHourWord))\#(unit)\#(part)?)"#
      + #"|(?:el\s+|la\s+)?(?:mediodia|medianoche))"#
  }()

  // MARK: - French

  /// "avant 15:00", "avant midi", "pour 15h", "après 18h", "au plus tard à 17h", "17h au
  /// plus tard". "Après midi" is the afternoon.
  static let frenchBoundClockPattern: String = {
    let lead = #"avant|pour|apres(?!\s+midi)|d['’]ici(?:\s+a)?|jusqu['’]a|au\s+plus\s+tard\s+a"#
    return
      #"\#(latinStart)(?:(\#(lead))\s+\#(frenchBoundClock)|(?:a\s+)?\#(frenchBoundClock)\s+(au\s+plus\s+tard))"#
      + boundClockEnd + "|\(frenchRangePattern)"
  }()

  /// "avant demain 15h", "d'ici vendredi à midi". "Pour" often names the day
  /// of an appointment ("table pour demain à 20h"), whose clock is its start.
  static let frenchDueDayClock: Rule<Bool> = keepsDueDayClock(
    frenchBoundClock, lead: "a", steppingOver: frenchRangePattern,
    after:
      #"(?:avant|d['’]ici|jusqu['’]au?|echeance\s*:?|date\s+limite\s*:?)\s+(?:le\s+)?(?:\#(frenchDayPattern))"#,
    unlessRepeating: { french.repeats })

  private static let frenchBoundClock =
    #"(?:(?:\#(colonClock)|(?<![\p{N}:.,])\d{1,2}\s*h(?:\s*\d{2})?)(?:\s+(?:\#(frenchDayPart)))?|midi|minuit)"#

  // MARK: - Italian

  /// "entro le 15:00", "prima delle 3 del pomeriggio", "per le 15.30", "fino a
  /// mezzanotte", "alle 17:00 al più tardi".
  static let italianBoundClockPattern: String = {
    let lead =
      #"entro|prima\s+(?:di|delle|dell['’])|dopo|fino\s+(?:ad?|alle|all['’])|per(?=\s+(?:le|l['’]|mezz))"#
      + #"|non\s+(?:piu\s+tardi|oltre)(?:\s+(?:di|delle|dell['’]))?|al\s+piu\s+tardi\s+(?:a|alle|all['’])"#
    return
      #"\#(latinStart)(?:(\#(lead))\#(italianSeparator)(?:le\s+|l['’])?\#(italianBoundClock)|(?:alle\s+)?\#(italianBoundClock)\s+(al\s+piu\s+tardi))"#
      + boundClockEnd + "|\(italianFromToPattern)|\(italianBetweenPattern)"
  }()

  /// "entro venerdì alle 15:00". "Per" often names the day of an appointment
  /// ("tavolo per domani alle 21:00"), whose clock is its start.
  static let italianDueDayClock: Rule<Bool> = keepsDueDayClock(
    italianBoundClock, lead: "alle|a", steppingOver: "\(italianFromToPattern)|\(italianBetweenPattern)",
    after:
      #"(?:entro|scadenza|scade|fino\s+al?|non\s+oltre|data\s+limite)(?:\s*:\s*|\s+)(?:il\s+)?(?:\#(italianDayPattern))"#,
    unlessRepeating: { italian.repeats })

  private static let italianBoundClock: String = {
    let part = #"(?:\s+(?:di|del|della|nel|nella)\s+(?:mattina|mattino|pomeriggio|sera|notte)|\s*[ap]\.?\s?m\.?)"#
    let half = #"(?:\s+e\s+(?:mezza|mezzo|un\s+quarto)|\s+meno\s+un\s+quarto)?"#
    return
      #"(?:(?:ore\s+)?(?:(?<![\p{N}:.,])\d{1,2}[.:]\d{2}\#(part)?|(?:\#(italianHourWord))\#(half)\#(part))"#
      + #"|mezzogiorno|mezzanotte)"#
  }()

  // MARK: - Portuguese

  /// "até 15:00", "antes das 15h", "até o meio-dia", "depois das 18h", "às 17h
  /// no máximo".
  static let portugueseBoundClockPattern: String = {
    let lead =
      #"ate(?:\s+(?:as?|ao?|o))?|(?:antes|depois)\s+d(?:as?|e|o)|apos(?:\s+(?:as?|o))?|no\s+maximo\s+(?:ate\s+)?as?"#
    return
      #"\#(latinStart)(?:(\#(lead))\s+\#(portugueseBoundClock)|(?:as?\s+)?\#(portugueseBoundClock)\s+(no\s+maximo))"#
      + boundClockEnd + "|\(portugueseRangePattern)"
  }()

  /// "até amanhã às 15h". "Para" often names the day of an appointment ("mesa
  /// para amanhã às 21h"), whose clock is its start.
  static let portugueseDueDayClock: Rule<Bool> = keepsDueDayClock(
    portugueseBoundClock, lead: "as?|ao", steppingOver: portugueseRangePattern,
    after: #"(?:ate|prazo\s*:?|vence)\s+(?:(?:o|a)\s+(?=dia|fim|proxim))?(?:\#(portugueseDayPattern))"#,
    unlessRepeating: { portuguese.repeats })

  private static let portugueseBoundClock: String = {
    let part = #"(?:\s+(?:\#(portugueseDayPart)))"#
    return
      #"(?:(?<![\p{N}:.,])\d{1,2}(?:\s*h(?:\s*\d{2})?(?:\s*min)?|[:：]\d{2}(?:\s*h)?)\#(part)?"#
      + #"|(?:\d{1,2}|uma|duas|tres)(?:\s+horas?)?\#(part)|meio[-\s]?dia|meia[-\s]?noite)"#
  }()

  // MARK: - Japanese

  /// "15時までに", "午後3時まで", "3時半前に", "18時以降".
  static let japaneseBoundClockPattern =
    "(\(japaneseBound(#"以降|以後|\#(japaneseDeadlineWord)"#)))|\(japaneseRangePattern)"

  /// The clock of a deadline, which makes the day before it the due day
  /// ("明日の15時までに").
  static let japaneseDeadlineClock = japaneseBound(japaneseDeadlineWord)

  private static let japaneseDeadlineWord = "まで(?:に)?|以前|より前|\(japaneseBefore)"

  /// 前 as "before". The 前 of 前後 ("around") and of a family name (前田) is
  /// another word.
  static let japaneseBefore = "前(?![後田川原島橋])"

  private static func japaneseBound(_ words: String) -> String {
    "(?:\(japaneseRangePart))?(?:\(japaneseRangeClock))(?:頃|ごろ)?(?:\(words))"
  }

  // MARK: - Korean

  /// "오후 3시까지", "15:00까지", "3시 전에", "오후 6시 이후에".
  static let koreanBoundClockPattern =
    "(\(koreanBound(#"이후(?:에|로)?|\#(koreanDeadlineWord)"#)))|\(koreanRangePattern)"

  /// The clock of a deadline, which makes the day before it the due day ("내일
  /// 오후 3시까지").
  static let koreanDeadlineClock = koreanBound(koreanDeadlineWord)

  private static let koreanDeadlineWord = "까지(?:는)?|이전(?:에)?|전(?:에|까지)?"

  private static func koreanBound(_ words: String) -> String {
    "(?:\(koreanRangePart))?(?:\(koreanRangeClock))(?:\\s*쯤)?\\s*(?:\(words))\(hangulEnd)"
  }
}
