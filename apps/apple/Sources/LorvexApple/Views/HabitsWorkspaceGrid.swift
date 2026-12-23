import SwiftUI
import LorvexCore

extension HabitsWorkspaceView {
  /// The visible habits grouped by cadence bucket, non-empty buckets only, in
  /// Daily → Weekly → Monthly order. Order within a bucket follows the stored
  /// habit order.
  func habitGroups(_ habits: [LorvexHabit]) -> [(bucket: HabitCadenceBucket, habits: [LorvexHabit])] {
    let grouped = Dictionary(grouping: habits) {
      HabitCadenceBucket(frequencyType: $0.frequencyType)
    }
    return HabitCadenceBucket.allCases.compactMap { bucket in
      guard let habits = grouped[bucket], !habits.isEmpty else { return nil }
      return (bucket, habits)
    }
  }
}

/// The three cadence buckets the habit board groups by. Derived from a habit's
/// `frequency_type` via the same mapping as the card's rhythm strip, so a
/// "specific weekdays" or "N times a week" habit groups under Weekly.
enum HabitCadenceBucket: Int, CaseIterable, Hashable {
  case daily = 0
  case weekly = 1
  case monthly = 2

  init(frequencyType: String) {
    switch HabitRhythmStrip.granularity(forFrequencyType: frequencyType) {
    case .day: self = .daily
    case .week: self = .weekly
    case .month: self = .monthly
    }
  }

  var title: String {
    switch self {
    case .daily:
      String(
        localized: "habits.frequency.daily", defaultValue: "Daily", table: "Localizable", bundle: LorvexL10n.bundle)
    case .weekly:
      String(
        localized: "habits.frequency.weekly", defaultValue: "Weekly", table: "Localizable", bundle: LorvexL10n.bundle)
    case .monthly:
      String(
        localized: "habits.frequency.monthly", defaultValue: "Monthly", table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }
}

enum HabitBoardMetrics {
  static let ringDiameter: CGFloat = 34
  /// From a row's highlight to its ring, which centers the ring over the
  /// glyph in the page's header.
  static let ringInset =
    WorkspaceTaskColumns.markerLeading - WorkspaceTaskColumns.edge
    - (ringDiameter - WorkspaceTaskColumns.markerWidth) / 2
  /// The gap that puts the habit's name on the page's text column.
  static let nameSpacing = LorvexTaskRow.titleInset - ringInset - ringDiameter
}

/// All rows in one cadence use precisely the same column widths and dates.
/// At compact widths the marks move under the name, leaving room to read it.
struct HabitBoardLayout {
  let historyWidth: CGFloat
  let progressWidth: CGFloat?
  let today: Date
  let columns: [Column]
  let spoken: [String]

  struct Column {
    let date: Date
    let top: String
    let bottom: String
  }

  init?(width: CGFloat, habit: LorvexHabit, day: String) {
    guard width >= 516, let anchor = LorvexDateFormatters.utcMidnight(ofDayKey: day) else { return nil }
    today = anchor
    historyWidth = min(448, floor(width * 0.46))
    progressWidth = width >= 790 ? 148 : nil
    spoken = HabitRhythmStrip.periodLabels(habit: habit, today: anchor, timeZone: .gmt)
    let dates = HabitRhythmStrip.periodStarts(habit: habit, today: anchor, timeZone: .gmt)
    let period = HabitRhythmStrip.granularity(forFrequencyType: habit.frequencyType)
    var top = Date.FormatStyle()
    var bottom = Date.FormatStyle()
    switch period {
    case .day:
      top = top.weekday(width >= 760 ? .abbreviated : .narrow)
      bottom = bottom.day()
    case .week:
      top = top.month(.abbreviated)
      bottom = bottom.day()
    case .month:
      top = top.year()
      bottom = bottom.month(.abbreviated)
    }
    top.timeZone = .gmt
    bottom.timeZone = .gmt
    top.calendar = Calendar(identifier: .gregorian)
    bottom.calendar = top.calendar
    columns = dates.map { Column(date: $0, top: $0.formatted(top), bottom: $0.formatted(bottom)) }
  }
}

struct HabitBoardDates: View {
  let board: HabitBoardLayout

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(board.columns.enumerated()), id: \.element.date) { index, column in
        let current = index == board.columns.count - 1
        VStack(spacing: LorvexDesign.Spacing.xxs) {
          Text(verbatim: column.top)
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(current ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
          Text(verbatim: column.bottom)
            .font(LorvexDesign.Typography.primaryEmphasis.monospacedDigit())
            .foregroundStyle(current ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
        .help(index < board.spoken.count ? board.spoken[index] : "")
      }
    }
    .frame(width: board.historyWidth)
    // Each mark speaks the full date and status, even in a scrolled group.
    .accessibilityHidden(true)
  }
}
