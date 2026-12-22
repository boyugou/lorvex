import Foundation

/// An amount of time before or after something ("30 minutes before dinner",
/// "2 horas antes del vuelo") says when, not how long. The amount stays in the
/// title: read as a length it would leave "Take pill before dinner", which says
/// something else. A word that opens a length ("for 30 minutes before bed")
/// makes it one again.
extension LorvexCaptureVocabulary {
  /// Keeps what `length` matches in the title when one of `words` follows it.
  /// Only the amount is kept, so a rule can still read what comes after it, and
  /// an amount before a due day ("2 hours before Friday") is left to the length
  /// rule. `due` is the language's due-day rules.
  private static func keepsOffset(
    _ length: String, before words: String, due: @escaping @Sendable () -> [Rule<Day>],
    when isOffset: @escaping @Sendable (Match) -> Bool
  ) -> Rule<Bool> {
    Rule(pattern: #"(?:\#(length))(?=\s+(?:\#(words))(?![\p{Latin}\p{N}-]))"#) { match in
      guard isOffset(match), let end = Range(match.result.range, in: match.source)?.upperBound else { return nil }
      let next = match.source[end...].firstIndex { !$0.isWhitespace } ?? match.source.endIndex
      let rest = NSRange(next..., in: match.source)
      let namesDueDay = due().contains {
        $0.expression?.firstMatch(in: match.source, options: .anchored, range: rest) != nil
      }
      return namesDueDay ? nil : true
    }
  }

  /// "Early", "late", and "ahead" describe the amount only at the end of its
  /// phrase: "30 min late lunch" is a half hour for a late lunch.
  static let englishOffset: Rule<Bool> = keepsOffset(
    englishLengthPattern,
    before: #"before|after|(?:early|earlier|late|ahead|beforehand|prior)(?=\s*(?:$|[,.;:!?)]|(?:for|to|than|of)\s))"#,
    due: { english.due },
    when: { $0.group(0)?.lowercased().hasPrefix("for") == false })

  static let spanishOffset: Rule<Bool> = keepsOffset(
    spanishLengthPattern, before: #"antes|despues|mas\s+tarde|de\s+(?:antelacion|anticipacion|retraso)"#,
    due: { spanish.due }, when: { $0.group(1) == nil && spanishLength($0) != nil })

  /// "2h avant le vol" is an amount, though "2h" alone is a clock time.
  static let frenchOffset: Rule<Bool> = keepsOffset(
    frenchLengthPattern,
    before: #"avant|apres(?![-\s]*(?:midi|demain))|plus\s+(?:tot|tard)|(?:en|d['’])\s*avance|(?:en|de)\s+retard"#,
    due: { french.due },
    when: { match in
      guard match.group(1) == nil, !["a", "vers", "des", "dans"].contains(wordBefore(match)) else { return false }
      return match.group(4).flatMap(decimalAmount).map { $0 <= 12 } ?? true
    })

  static let italianOffset: Rule<Bool> = keepsOffset(
    italianLengthPattern,
    before: #"prima|dopo(?!\s+domani)|piu\s+tardi|(?:in|di)\s+(?:anticipo|ritardo)"#,
    due: { italian.due }, when: { $0.group(1) == nil && italianLength($0) != nil })

  /// "2h antes do voo" is an amount, though "2h" alone is a clock time.
  static let portugueseOffset: Rule<Bool> = keepsOffset(
    portugueseLengthPattern,
    before: #"antes|depois(?!\s+de\s+amanha)|apos|mais\s+(?:cedo|tarde)|de\s+(?:antecedencia|atraso)"#,
    due: { portuguese.due },
    when: { match in
      guard match.group(1) == nil, !["as", "a", "das", "ate", "em"].contains(wordBefore(match)) else { return false }
      return match.group(4).flatMap(decimalAmount).map { $0 <= 12 } ?? true
    })

  static let polishOffset: Rule<Bool> = keepsOffset(
    polishLengthPattern, before: #"przed(?!\s+poludniem)|po(?!\s+poludniu)"#,
    due: { polish.due },
    when: { !["na", "przez"].contains($0.group(1)?.lowercased()) && polishLength($0) != nil })

  static let indonesianOffset: Rule<Bool> = keepsOffset(
    indonesianLengthPattern, before: "sebelum|setelah|sesudah", due: { indonesian.due },
    when: { $0.group(1) == nil && indonesianLength($0) != nil })

  static let malayOffset: Rule<Bool> = keepsOffset(
    malayLengthPattern, before: "sebelum|selepas|setelah|sesudah", due: { malay.due },
    when: { $0.group(1) == nil && malayLength($0) != nil })
}
