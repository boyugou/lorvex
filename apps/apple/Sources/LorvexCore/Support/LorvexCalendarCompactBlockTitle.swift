import NaturalLanguage
import SwiftUI
import Synchronization

#if os(macOS)
  import AppKit
#elseif os(iOS)
  import UIKit
#endif

/// A tall lane can wrap a title across more lines. Where the whole word
/// would crowd out the next one, keep a short prefix instead. A lane too narrow for any
/// meaningful text shows a more indicator. Its owning block still opens and
/// exposes the complete title to VoiceOver.
public struct LorvexCalendarCompactBlockTitle: View {
  private let title: String
  private let isDone: Bool
  private let handoff: ScheduleHandoff?
  private let width: CGFloat
  private let inStack: Bool
  /// ``LorvexDesign/CalendarMetrics/compactBlockText``'s size, scaled with
  /// the text.
  @ScaledMetric(relativeTo: .caption2) private var baseSize: CGFloat = 11

  public init(
    _ title: String, width: CGFloat, isDone: Bool = false, handoff: ScheduleHandoff? = nil, inStack: Bool = false
  ) {
    self.inStack = inStack
    self.handoff = handoff
    self.title = title
    self.width = width
    self.isDone = isDone
  }

  public var body: some View {
    if let handoff {
      ViewThatFits(in: .vertical) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          compactTitle
          handoff.calendarCaption
        }
        compactTitle
      }
    } else {
      compactTitle
    }
  }

  private var compactTitle: some View {
    let fit = LorvexCalendarCompactTitleFit.presentation(title: title, size: baseSize, width: width)
    return Group {
      if let text = fit.text {
        Text(userContent: text)
          .lineLimit(inStack || fit.lineLimit == 1 ? fit.lineLimit : 5)
          .font(
            .system(  // lorvex-design-token: allow
              size: fit.size,
              weight: LorvexDesign.CalendarMetrics.blockTitleWeight
            )
            .width(.condensed)
          )
          .strikethrough(isDone)
          .foregroundStyle(isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      } else {
        Image(systemName: "ellipsis")
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .clipped()
  }
}

/// Fits the text to the same face and width that the compact block draws.
enum LorvexCalendarCompactTitleFit {
  static let minimumScale: CGFloat = 0.8

  /// Leave room for layout's glyph rounding before choosing a wrap.
  private static let layoutAllowance: CGFloat = 0.5

  struct Presentation {
    let text: String?
    let size: CGFloat
    let lineLimit: Int
  }

  static func presentation(title: String, size: CGFloat, width: CGFloat) -> Presentation {
    let fittedSize = size * scale(title: title, size: size, width: width)
    let room = width - layoutAllowance
    var text = ""
    var cursor = title.startIndex
    var hasReadableText = false
    var lineLimit = 3
    for run in runs(in: title) {
      text.append(contentsOf: title[cursor..<run.startIndex])
      cursor = run.endIndex
      if LorvexUserContentTypesetting.containsCJK(run) {
        // The system wraps these scripts at permitted character boundaries.
        text.append(contentsOf: run)
        hasReadableText = hasReadableText || run.first.map { wordWidth(String($0), size: fittedSize) <= room } == true
      } else if marksNoWordBoundary(run) {
        // Let the system use its dictionary for this run. If even a
        // dictionary word cannot fit, use the system's single-line truncation
        // to avoid inserting a break inside that word.
        let words = dictionaryWords(in: String(run))
        let tooWide = words.contains { wordWidth($0, size: fittedSize) > room }
        if tooWide { lineLimit = 1 }
        text.append(contentsOf: run)
        hasReadableText =
          hasReadableText
          || words.first.map {
            wordWidth($0, size: fittedSize) <= room || shortenedWord($0, size: fittedSize, room: room) != nil
          } == true
      } else if wordWidth(String(run), size: fittedSize) <= room {
        text.append(contentsOf: run)
        hasReadableText = true
      } else if let shortened = shortenedWord(run, size: fittedSize, room: room) {
        text += shortened
        hasReadableText = true
      } else {
        text += "…"
      }
    }
    text.append(contentsOf: title[cursor...])
    return Presentation(text: hasReadableText ? text : nil, size: fittedSize, lineLimit: lineLimit)
  }

  /// 1 while the longest indivisible word fits, otherwise the scale that
  /// makes it fit, no smaller than the floor. CJK runs already wrap naturally.
  static func scale(title: String, size: CGFloat, width: CGFloat) -> CGFloat {
    guard width > 0 else { return 1 }
    let room = width - layoutAllowance
    let widest =
      words(in: title).lazy.filter { !$0.wrapsBetweenCharacters }
      .map { wordWidth($0.text, size: size) }.max() ?? 0
    guard widest > room, widest > 0 else { return 1 }
    // At larger type sizes, a seven-day column can spend more of its
    // vertical room on whole words by fitting them at a still-large size.
    let floor = width < 48 ? min(minimumScale, 12 / size) : minimumScale
    // System fonts change their optical proportions as the point size changes.
    // Leave extra room when estimating a new size from the original glyphs.
    return max(floor, (room - 1.5) / widest)
  }

  /// Fitting an overwide word takes only a few measurements in a narrow
  /// lane. Do not draw a lone Latin letter with an ellipsis.
  private static func shortenedWord(_ word: some StringProtocol, size: CGFloat, room: CGFloat) -> String? {
    var prefix = ""
    for character in word {
      let next = prefix + String(character)
      if wordWidth(next + "…", size: size) > room { break }
      prefix = next
    }
    return prefix.count >= 2 ? prefix + "…" : nil
  }

  /// A run of a title that a line should not break inside, unless it is text
  /// that wraps between its own characters.
  struct Word {
    let text: String
    let wrapsBetweenCharacters: Bool
  }

  /// Measure a compound at the same breaks the text system can use. Keep
  /// the hyphen with the preceding letters. Dates and nonbreaking hyphens
  /// stay intact. Substrings retain their indices in the original title.
  private static func runs(in title: String) -> [Substring] {
    let runs = title.split(whereSeparator: \.isWhitespace)
    guard title.contains("-") || title.contains("‐") else { return runs }
    return runs.flatMap { run -> [Substring] in
      var parts: [Substring] = []
      var start = run.startIndex
      for i in run.indices where run[i] == "-" || run[i] == "‐" {
        let next = run.index(after: i)
        guard i > start, next < run.endIndex, run[run.index(before: i)].isLetter, run[next].isLetter else { continue }
        parts.append(run[start..<next])
        start = next
      }
      parts.append(run[start...])
      return parts
    }
  }

  /// The words of `title`: the runs between spaces, with a run in a script that
  /// marks no word boundary (Thai, Lao, Myanmar, Khmer) cut into the
  /// dictionary words the system breaks lines between, and a run that holds
  /// Chinese, Japanese, or Korean kept whole and marked as wrapping between
  /// characters.
  static func words(in title: String) -> [Word] {
    runs(in: title).flatMap { run -> [Word] in
      if LorvexUserContentTypesetting.containsCJK(run) {
        return [Word(text: String(run), wrapsBetweenCharacters: true)]
      }
      guard marksNoWordBoundary(run) else {
        return [Word(text: String(run), wrapsBetweenCharacters: false)]
      }
      return dictionaryWords(in: String(run)).map { Word(text: $0, wrapsBetweenCharacters: false) }
    }
  }

  /// Whether `run` holds a character of Thai, Lao, Myanmar, or Khmer.
  private static func marksNoWordBoundary(_ run: Substring) -> Bool {
    run.unicodeScalars.contains { scalar in
      (0x0E00...0x0EFF).contains(scalar.value)  // Thai, Lao
        || (0x1000...0x109F).contains(scalar.value)  // Myanmar
        || (0x1780...0x17FF).contains(scalar.value)  // Khmer
    }
  }

  /// The dictionary words of `run`, from the system's word tokenizer; the run
  /// itself when the tokenizer finds none. A block redraws as its lane
  /// resizes, so the segmentation of a title is kept.
  private static func dictionaryWords(in run: String) -> [String] {
    if let cached = dictionaryWordCache.withLock({ $0[run] }) { return cached }
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.string = run
    var found: [String] = []
    tokenizer.enumerateTokens(in: run.startIndex..<run.endIndex) { range, _ in
      found.append(String(run[range]))
      return true
    }
    let words = found.isEmpty ? [run] : found
    dictionaryWordCache.withLock { cache in
      if cache.count >= dictionaryWordCacheLimit { cache.removeAll() }
      cache[run] = words
    }
    return words
  }

  private static let dictionaryWordCache = Mutex<[String: [String]]>([:])
  private static let dictionaryWordCacheLimit = 512

  /// The word's width in the title face (`LorvexDesign.CalendarMetrics
  /// .blockTitleWeight`, condensed). The watch draws no calendar grid, so it
  /// takes a per-letter estimate.
  private static func wordWidth(_ word: String, size: CGFloat) -> CGFloat {
    #if os(macOS)
      let font = NSFont.systemFont(ofSize: size, weight: .semibold, width: .condensed)
      return (word as NSString).size(withAttributes: [.font: font]).width
    #elseif os(iOS)
      let font = UIFont.systemFont(ofSize: size, weight: .medium, width: .condensed)
      return (word as NSString).size(withAttributes: [.font: font]).width
    #else
      return ceil(CGFloat(word.count) * size * 0.5)
    #endif
  }
}
