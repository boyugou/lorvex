import SwiftUI

extension LorvexHabit {
  /// Lowering the daily goal leaves earned check-ins intact. Until the count
  /// returns to one, keep the stepper and never turn a ring tap into Reset.
  public var usesCheckInCount: Bool { targetCount > 1 || completionsToday > 1 }
}

/// What checking a habit in does to the day it is checked in on: a habit kept
/// once a day toggles, and one counted several times a day adds one until it
/// meets its count, after which checking in does nothing, so a tap never wipes
/// a day's tally. The menu bar panel and both day reviews share the rule.
///
/// A surface that shows a habit's standing for its period (the Habits screens)
/// judges by ``Basis/period`` instead: a habit kept once a week or a month whose
/// period earlier days already met, and which holds no check-in today, has
/// nothing to check in, since another one would only over-log the period.
public enum LorvexHabitCheckIn: Equatable, Sendable {
  case complete
  case uncomplete
  case addOne
  case none

  /// What a check-in is read against: the day it is made on, as on a day's
  /// list of open habits, or the habit's period (``HabitPeriodProgress``).
  public enum Basis: Equatable, Sendable {
    case day
    case period
  }

  /// The check-in for `habit`, read against its completions on the day the
  /// habit was loaded for (and, on the period basis, its period's met days).
  public static func action(for habit: LorvexHabit, basis: Basis = .day) -> LorvexHabitCheckIn {
    let target = max(habit.targetCount, 1)
    let isMet = habit.completionsToday >= target
    if habit.usesCheckInCount { return isMet ? .none : .addOne }
    if isMet { return .uncomplete }
    if basis == .period, HabitPeriodProgress.current(habit: habit).isComplete { return .none }
    return .complete
  }
}

/// A habit's check-in ring: a neutral track, the day's progress in `tint`, and
/// a check once the day's count is met. Until then a ring that is the habit's
/// only mark, as in a habit grid, carries the habit's `symbol` at its center.
///
/// A habit kept several times a day can draw its ring as `segments` arcs, one
/// per check-in, so the count reads without a number: two of three arcs
/// filled is two of three done. Two to twelve segments are drawn apart; any
/// other count draws one continuous ring.
///
/// A habit set aside for the day (`isSkipped`) draws a ring of dots in place of
/// the track and carries the skip glyph (``LorvexHabitSkip/glyph``) at its
/// center, in the secondary style: set apart by shape rather than by color,
/// and quiet, since nothing is asked of the habit that day.
///
/// The stroke and the center glyphs grow with `diameter`, so the same ring
/// reads at a row's size and at a grid tile's.
public struct LorvexHabitCheckRing: View {
  public var fraction: Double
  public var tint: Color
  public var diameter: CGFloat
  public var symbol: String?
  public var segments: Int
  public var isSkipped: Bool

  public init(
    fraction: Double, tint: Color, diameter: CGFloat = 18, symbol: String? = nil, segments: Int = 1,
    isSkipped: Bool = false
  ) {
    self.fraction = fraction
    self.tint = tint
    self.diameter = diameter
    self.symbol = symbol
    self.segments = segments
    self.isSkipped = isSkipped
  }

  /// 2pt on a row's ring, about a tenth of the diameter on a larger one.
  private var lineWidth: CGFloat { max(2, (diameter * 0.1).rounded()) }

  /// A row's ring keeps the caption-sized check; a tile's check scales with it.
  private var checkFont: Font {
    diameter < 24
      ? LorvexDesign.Typography.tertiaryText.weight(.bold)
      : .system(size: diameter * 0.42, weight: .bold)  // lorvex-design-token: allow
  }

  public var body: some View {
    ZStack {
      if isSkipped {
        LorvexDottedRing(dotDiameter: lineWidth).fill(.tertiary)
      } else if LorvexRingSegments.isSegmented(segments) {
        LorvexRingSegments(
          segments: segments, fraction: fraction, tint: AnyShapeStyle(tint), lineWidth: lineWidth,
          diameter: diameter)
      } else {
        Circle().stroke(.tertiary, lineWidth: lineWidth)
        LorvexProgressArc(fraction: fraction, style: tint, lineWidth: lineWidth)
      }
      if fraction >= 1 {
        Image(systemName: "checkmark")
          .font(checkFont)
          .imageScale(diameter < 24 ? .small : .medium)
          .foregroundStyle(tint)
      } else if isSkipped {
        Image(systemName: LorvexHabitSkip.glyph)
          .font(.system(size: diameter * 0.42, weight: .semibold))  // lorvex-design-token: allow
          .foregroundStyle(Color.secondary)
      } else if let symbol {
        Image(systemName: symbol)
          .font(.system(size: diameter * 0.4, weight: .semibold))  // lorvex-design-token: allow
          .foregroundStyle(tint)
      }
    }
    .frame(width: diameter, height: diameter)
    .contentShape(Circle())
    .reduceMotionAnimation(LorvexDesign.Motion.progress, value: fraction)
  }
}

/// A habit as a habit grid draws it: its check-in ring, carrying the habit's
/// symbol until the day's count is met, over its name. The ring takes the
/// habit's identity color, and the done color with a check once met, when the
/// name quiets to secondary. A skipped habit's ring is set aside
/// (``LorvexHabitCheckRing``) and its name is quiet too.
public struct LorvexHabitRingTile: View {
  private let name: String
  private let symbol: String?
  private let fraction: Double
  private let tint: Color
  private let diameter: CGFloat
  private let nameFont: Font
  private let nameLines: Int
  private let detail: String?
  private let segments: Int
  private let isSkipped: Bool

  /// `fraction` is the day's count over its target, `tint` the habit's
  /// identity color (``LorvexHabitPalette``), and `symbol` a resolved SF
  /// Symbol name (``LorvexSymbol``). `segments` is the day's target, so a
  /// habit kept several times a day draws one arc per check-in
  /// (``LorvexHabitCheckRing``). `detail`, when set, is a quiet line under the
  /// name, such as that habit's count in numbers. `isSkipped` marks a habit
  /// set aside for the day.
  public init(
    name: String, symbol: String?, fraction: Double, tint: Color, diameter: CGFloat,
    nameFont: Font = LorvexDesign.Typography.tertiaryText, nameLines: Int = 2,
    detail: String? = nil, segments: Int = 1, isSkipped: Bool = false
  ) {
    self.name = name
    self.symbol = symbol
    self.fraction = min(max(fraction, 0), 1)
    self.tint = tint
    self.diameter = diameter
    self.nameFont = nameFont
    self.nameLines = nameLines
    self.detail = detail
    self.segments = segments
    self.isSkipped = isSkipped
  }

  private var isMet: Bool { fraction >= 1 }

  public var body: some View {
    VStack(spacing: LorvexDesign.Spacing.xs) {
      LorvexHabitCheckRing(
        fraction: fraction, tint: isMet ? LorvexDesign.Palette.done : tint, diameter: diameter,
        symbol: symbol, segments: segments, isSkipped: isSkipped)
      VStack(spacing: 0) {
        Text(userContent: name)
          .font(nameFont)
          .foregroundStyle(
            isMet || isSkipped ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
          )
          .lineLimit(nameLines)
          // Every name in a grid keeps the one font, so the names read as one
          // row of labels; a long name tightens its letters, then truncates.
          .allowsTightening(true)
        if let detail {
          Text(detail)
            .font(nameFont)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, alignment: .top)
  }
}

/// Habits on the reviewed day. The Mac journal checklist puts each name
/// beside its symbol and check-in, with a tally above the rows. In a grid,
/// each habit is its ring over its name (``LorvexHabitRingTile``), and a tap
/// checks it in on that day (``LorvexHabitCheckIn``). A habit counted more
/// than once a day shows its count under its name. As many columns as the
/// width holds take the habits in order, spread evenly over the rows
/// (``LorvexBalancedGrid``) at the column widths Today's habit grid uses, so a
/// review keeps them where they are from day to day. A review that can no
/// longer be written, and a habit counted several times a day once its count
/// is met, show their rings at full strength without taking taps.
///
/// A tap shows its result at once: the tile draws the count the check-in will
/// leave while the write and the reload that follows it run, then the
/// reloaded habits take over, so a failed write falls back to what is stored.
///
/// The identifier names the section; each habit's identifier appends
/// the habit id.
public struct LorvexReviewHabitList: View {
  public enum Layout { case grid, checklist }
  private let layout: Layout
  private let label: String
  private let habits: [LorvexHabit]
  private let checkInLabel: String
  private let identifier: String
  private let isEnabled: Bool
  private let pastDay: String?
  @Environment(\.dynamicTypeSize) private var typeSize
  private let checkIn: (LorvexHabit) async -> Void

  /// The count each in-flight check-in will leave, by habit id, drawn until
  /// the check-in returns.
  @State private var pendingCounts: [String: Int] = [:]
  @ScaledMetric(relativeTo: .body) private var ringDiameter: CGFloat = 34
  @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 76
  @ScaledMetric(relativeTo: .body) private var maximumColumnWidth: CGFloat = 96

  public init(
    label: String, habits: [LorvexHabit], checkInLabel: String, identifier: String,
    isEnabled: Bool = true, layout: Layout = .grid, pastDay: String? = nil,
    checkIn: @escaping (LorvexHabit) async -> Void
  ) {
    self.layout = layout
    self.label = label
    self.habits = habits
    self.checkInLabel = checkInLabel
    self.identifier = identifier
    self.isEnabled = isEnabled
    self.pastDay = pastDay
    self.checkIn = checkIn
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      let met = habits.filter {
        (pendingCounts[$0.id] ?? $0.completionsToday) >= max($0.targetCount, 1)
      }.count
      let title = pastDay.map { "\(label) · \($0)" } ?? label
      LorvexPageLabel(title, trailing: "\(met.formatted()) / \(habits.count.formatted())")
      if layout == .checklist || typeSize.isAccessibilitySize {
        VStack(spacing: 0) {
          ForEach(habits) { habit in tile(habit) }
        }
      } else {
        LorvexBalancedGrid(
          minimumColumnWidth: columnWidth, maximumColumnWidth: maximumColumnWidth,
          columnSpacing: LorvexDesign.Spacing.s, rowSpacing: LorvexDesign.Spacing.m
        ) {
          ForEach(habits) { habit in tile(habit) }
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier)
  }

  private func tile(_ stored: LorvexHabit) -> some View {
    var habit = stored
    if let pending = pendingCounts[stored.id] { habit.completionsToday = pending }
    let target = max(habit.targetCount, 1)
    let isMet = habit.completionsToday >= target
    let action = LorvexHabitCheckIn.action(for: habit)
    let count = habit.usesCheckInCount ? "\(habit.completionsToday)/\(target)" : nil
    return Button {
      Task { await perform(stored) }
    } label: {
      if layout == .checklist {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Image(systemName: LorvexSymbol.name(for: habit.icon, fallback: "repeat"))
            .foregroundStyle(LorvexHabitPalette.baseColor(for: habit))
            .frame(width: 22)
          Text(userContent: habit.name)
            .font(LorvexDesign.Typography.primaryText)
            .foregroundStyle(isMet ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
          Spacer(minLength: LorvexDesign.Spacing.s)
          if habit.usesCheckInCount {
            Text("\(habit.completionsToday.formatted())/\(target.formatted())")
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)
          }
          LorvexHabitCheckRing(
            fraction: Double(habit.completionsToday) / Double(target),
            tint: isMet ? LorvexDesign.Palette.done : LorvexHabitPalette.baseColor(for: habit),
            diameter: 16, segments: target)
        }
        .padding(.vertical, LorvexDesign.Spacing.sm)
        .contentShape(Rectangle())
      } else if typeSize.isAccessibilitySize {
        HStack(spacing: LorvexDesign.Spacing.m) {
          LorvexHabitCheckRing(
            fraction: Double(habit.completionsToday) / Double(target),
            tint: isMet ? LorvexDesign.Palette.done : LorvexHabitPalette.baseColor(for: habit),
            diameter: min(ringDiameter, 48),
            symbol: LorvexSymbol.name(for: habit.icon, fallback: "repeat"), segments: target)
          VStack(alignment: .leading) {
            Text(userContent: habit.name)
              .font(LorvexDesign.Typography.primaryText)
              .fixedSize(horizontal: false, vertical: true)
            if habit.usesCheckInCount {
              Text("\(habit.completionsToday.formatted())/\(target.formatted())")
                .font(LorvexDesign.Typography.tertiaryText)
                .foregroundStyle(.secondary)
            }
          }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, LorvexDesign.Spacing.s)
        .contentShape(Rectangle())
      } else {
        LorvexHabitRingTile(
          name: habit.name,
          symbol: LorvexSymbol.name(for: habit.icon, fallback: "repeat"),
          fraction: Double(habit.completionsToday) / Double(target),
          tint: LorvexHabitPalette.baseColor(for: habit),
          diameter: min(ringDiameter, 48),
          detail: habit.usesCheckInCount ? "\(habit.completionsToday.formatted())/\(target.formatted())" : nil,
          segments: target
        )
        .padding(.vertical, LorvexDesign.Spacing.xxs)
        .contentShape(Rectangle())
      }
    }
    .buttonStyle(LorvexTileButtonStyle())
    .disabled(!isEnabled || action == .none)
    .help(checkInLabel)
    .accessibilityLabel(habit.name)
    .accessibilityValue([pastDay, count].compactMap { $0 }.joined(separator: ", "))
    .accessibilityAddTraits(isMet ? .isSelected : [])
    .accessibilityIdentifier("\(identifier).\(habit.id)")
  }

  private func perform(_ habit: LorvexHabit) async {
    guard pendingCounts[habit.id] == nil else { return }
    let count: Int
    switch LorvexHabitCheckIn.action(for: habit) {
    case .complete: count = max(habit.targetCount, 1)
    case .uncomplete: count = 0
    case .addOne: count = habit.completionsToday + 1
    case .none: return
    }
    lorvexAnimated(LorvexDesign.Motion.quick) { pendingCounts[habit.id] = count }
    await checkIn(habit)
    pendingCounts[habit.id] = nil
  }
}
