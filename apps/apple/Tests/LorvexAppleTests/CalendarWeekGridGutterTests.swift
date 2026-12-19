#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  /// The header, the all-day strip and the hour gutter of the calendar grid
  /// share one gutter width. It fits the widest hour label and the widest word
  /// of the all-day label, each on one line.
  @MainActor
  @Suite struct CalendarWeekGridGutterTests {
    private static let englishHourLabels = ["12 AM", "10 AM", "11 PM"]

    /// The width of `text` on one line in the gutter's font, as SwiftUI lays it out.
    private static func lineWidth(_ text: String) -> CGFloat {
      NSHostingController(rootView: Text(text).font(LorvexDesign.Typography.tertiaryText))
        .sizeThatFits(in: CGSize(width: 10_000, height: 1_000)).width
    }

    /// A wrapped translation must not make a two-row strip taller than its
    /// pills. Resize limits are calculated from the pills, not the label.
    @Test func allDayTranslationsFitTheMinimumResizableStrip() throws {
      let languages = LorvexL10n.bundle.localizations.filter { $0 != "Base" }
      #expect(languages.contains("en") && languages.count > 1)
      for language in languages {
        let url = try #require(LorvexL10n.bundle.url(forResource: language, withExtension: "lproj"))
        let bundle = try #require(Bundle(url: url))
        let label = bundle.localizedString(forKey: "calendar.all_day_strip", value: nil, table: "Localizable")
        #expect(label != "calendar.all_day_strip", "\(language)")
        let width =
          CalendarWeekGridMetrics.gutterWidth(fittingHourLabels: [], allDayLabel: label)
          - CalendarWeekGridMetrics.gutterLabelInset
        let locale = Locale(identifier: language)
        let text = Text(label)
          .font(LorvexDesign.Typography.tertiaryText)
          .multilineTextAlignment(.trailing)
          .frame(width: width, alignment: .trailing)
          .environment(\.locale, locale)
        let pills = VStack(spacing: CalendarAllDayRows.spacing) {
          Text("Plan").lineLimit(1).padding(.vertical, LorvexDesign.Spacing.xxs)
          Text("+3").lineLimit(1).padding(.vertical, LorvexDesign.Spacing.xxs)
        }
        .font(LorvexDesign.Typography.tertiaryText)
        .environment(\.locale, locale)
        let size = CGSize(width: width, height: 1_000)
        let height = NSHostingController(rootView: text).sizeThatFits(in: size).height
        let limit = NSHostingController(rootView: pills).sizeThatFits(in: size).height
        #expect(height <= limit, "\(language) — \(label)")
      }
    }

    /// English asks for nothing beyond the stock width, so its grid does not move.
    @Test func englishLabelsKeepTheStockGutter() {
      let fitted = CalendarWeekGridMetrics.gutterWidth(
        fittingHourLabels: Self.englishHourLabels, allDayLabel: "all-day")
      #expect(fitted == CalendarWeekGridMetrics.gutterWidth)
    }

    /// The all-day label's frame is the gutter less the inset and the label wraps
    /// between words, so the widest word on one line must fit that frame: a word
    /// wider than it would break inside itself.
    @Test(arguments: [
      "all-day", "ganztägig", "seharian", "giornata", "journée", "todo el día", "весь день", "முழு நாளும்",
      "تمام\u{200C}روز", "終日",
    ])
    func gutterHoldsTheWidestWordOfTheAllDayLabel(label: String) {
      let gutter = CalendarWeekGridMetrics.gutterWidth(
        fittingHourLabels: Self.englishHourLabels, allDayLabel: label)
      let widest = label.split(whereSeparator: \.isWhitespace).map { Self.lineWidth(String($0)) }.max() ?? 0
      let frame = gutter - CalendarWeekGridMetrics.gutterLabelInset
      #expect(widest <= frame, "\(label) needs \(widest) pt in a \(frame) pt label frame")
    }

    /// A label of several short words is measured by its widest word, not its
    /// whole width, since it wraps between the words.
    @Test func aWrappingLabelIsMeasuredByItsWidestWord() {
      let label = "todo el día"
      let frame = CalendarWeekGridMetrics.gutterWidth - CalendarWeekGridMetrics.gutterLabelInset
      #expect(Self.lineWidth(label) > frame)
      let fitted = CalendarWeekGridMetrics.gutterWidth(
        fittingHourLabels: Self.englishHourLabels, allDayLabel: label)
      #expect(fitted == CalendarWeekGridMetrics.gutterWidth)
    }
  }
#endif
