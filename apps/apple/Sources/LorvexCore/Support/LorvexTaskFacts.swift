import SwiftUI

struct TaskChecklistProgress {
  let done: Int
  let total: Int

  init(items: [TaskChecklistItem]) {
    total = items.count
    done = items.count { $0.completedAt != nil }
  }

  init?(_ task: LorvexTask, isFeatured: Bool) {
    guard task.status.isActive, !task.checklistItems.isEmpty else { return nil }
    self.init(items: task.checklistItems)
    // Today's running card puts this count beside the next actionable step.
    if isFeatured && task.status == .inProgress && task.delegation?.state != .returned && done < total {
      return nil
    }
  }

  var fraction: String { "\(done.formatted())/\(total.formatted())" }

  var spoken: String {
    let completed = done.formatted()
    let count = total.formatted()
    return String(
      localized: "a11y.task.checklist", defaultValue: "Checklist, \(completed) of \(count) completed",
      table: "Localizable", bundle: CoreL10n.bundle)
  }
}

/// One fact under a task's title: a symbol, its words and how much they ask
/// for. The symbols are those of the task's own fields: the calendar marks the
/// day it is planned for, the clock a time on the page's own day and the flag
/// the deadline.
public struct LorvexTaskFact: Equatable, Sendable {
  public enum Kind: String, Sendable {
    case started, blocked, handoff, time, finished, planned, hidden, pushed, due, checklist, list, repeats
  }

  public enum Tone: Sendable { case quiet, accent, dueSoon, overdue }

  public let kind: Kind
  public let symbol: String
  /// `nil` when the symbol says it alone.
  public let text: String?
  public let tone: Tone

  public init(_ kind: Kind, symbol: String, text: String?, tone: Tone = .quiet) {
    self.kind = kind
    self.symbol = symbol
    self.text = text
    self.tone = tone
  }

  public static func started(_ words: LorvexTaskFactWords) -> Self {
    .init(.started, symbol: "play.fill", text: words.started, tone: .accent)
  }

  /// Quiet on purpose: waiting on another task is a fact about the day's
  /// shape, not something the person did wrong.
  public static func blocked(_ words: LorvexTaskFactWords) -> Self {
    .init(.blocked, symbol: "lock.fill", text: words.blocked)
  }

  public static func handoff(_ marker: LorvexTaskDelegationMarker, label: String) -> Self {
    .init(
      .handoff, symbol: LorvexTaskDelegationMarker.systemImage, text: label,
      tone: marker.asksForAttention ? .accent : .quiet)
  }

  /// A time on the day the page is about ("9:45 – 10:45 AM"), in the accent
  /// while it runs.
  public static func time(_ label: String, isRunning: Bool = false) -> Self {
    .init(.time, symbol: "clock", text: label, tone: isRunning ? .accent : .quiet)
  }

  /// The day a task is planned for, with its time when it has one. Under a
  /// heading that names the day only the time is left to say.
  public static func planned(_ plan: LorvexTaskRowPlan) -> Self {
    .init(.planned, symbol: plan.namesDay ? "calendar" : "clock", text: plan.rowWork)
  }

  public static func hidden(_ day: String, _ words: LorvexTaskFactWords) -> Self {
    .init(.hidden, symbol: "eye.slash", text: words.hiddenUntil(day))
  }

  /// The deadline of a task with the stored day `dueDate`, or `nil` without
  /// one. A task that is done or cancelled has nothing left to be late for, so
  /// its deadline stays quiet.
  public static func due(
    _ dueDate: Date?, isActive: Bool, now: Date = Date(), timeZone: TimeZone
  ) -> Self? {
    due(
      dueDate, isActive: isActive, storageToday: PlannedDayBridge.storageDate(forLocalInstant: now, timeZone: timeZone))
  }

  /// The same deadline on a page that holds the product's logical day,
  /// `yyyy-MM-dd`.
  public static func due(_ dueDate: Date?, isActive: Bool, logicalDay: String) -> Self? {
    LorvexDateFormatters.ymdUTC.date(from: logicalDay).flatMap {
      due(dueDate, isActive: isActive, storageToday: $0)
    }
  }

  private static func due(_ dueDate: Date?, isActive: Bool, storageToday today: Date) -> Self? {
    guard let dueDate, let days = lorvexDayOffset(fromStorageDay: today, to: dueDate) else { return nil }
    let tone: Tone = !isActive || days > 1 ? .quiet : days < 0 ? .overdue : .dueSoon
    return .init(
      .due, symbol: tone == .overdue ? "flag.fill" : "flag",
      text: LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.deadline(dueDate, storageToday: today)), tone: tone)
  }

  /// The day a task was completed, or `nil` for one that is not.
  public static func finished(_ task: LorvexTask, now: Date = Date(), timeZone: TimeZone) -> Self? {
    task.completionDay(timeZone: timeZone).map {
      .init(
        .finished, symbol: "checkmark",
        text: LorvexDayPhrase.phrase(
          for: $0, storageToday: PlannedDayBridge.storageDate(forLocalInstant: now, timeZone: timeZone),
          position: .leading))
    }
  }

  /// How often a task has been put off ("Pushed 3 times").
  public static func pushed(_ label: String) -> Self {
    .init(.pushed, symbol: "arrow.uturn.forward", text: label)
  }

  public static func list(_ name: String) -> Self {
    .init(.list, symbol: "folder", text: name)
  }

  public static let repeats = Self(.repeats, symbol: "repeat", text: nil)

  /// What a task row says, in reading order: the state that explains the row,
  /// then when, then where. `plan` is the row's own, so a page that names the
  /// day leaves it out. A completed task says the day it was completed in place
  /// of its plan and its deadline, unless that is the `dayInHeading`.
  public static func row(
    _ task: LorvexTask, plan: LorvexTaskRowPlan?, words: LorvexTaskFactWords, isBlocked: Bool = false,
    timeLabel: String? = nil, timeIsRunning: Bool = false, pushedLabel: String? = nil, list: String? = nil,
    dayInHeading: String? = nil, isFeatured: Bool = false, now: Date = Date(), timeZone: TimeZone
  ) -> [Self] {
    var facts: [Self] = []
    let finishedDay = task.completionDay(timeZone: timeZone).map(LorvexDateFormatters.ymdUTC.string(from:))
    if task.status == .inProgress { facts.append(.started(words)) }
    if isBlocked { facts.append(.blocked(words)) }
    if let marker = LorvexTaskDelegationMarker(task: task) {
      facts.append(.handoff(marker, label: words.handoff(marker)))
    }
    if let timeLabel { facts.append(.time(timeLabel, isRunning: timeIsRunning)) }
    if finishedDay != nil, finishedDay != dayInHeading,
      let finished = finished(task, now: now, timeZone: timeZone)
    {
      facts.append(finished)
    }
    // One day is said once: the deadline names it when the plan adds no time.
    if finishedDay == nil, let plan, !(plan.sharesDeadline && plan.isDayOnly) { facts.append(.planned(plan)) }
    if !task.status.isResolved, let day = task.hiddenUntilShortLabel(now: now, timeZone: timeZone) {
      facts.append(.hidden(day, words))
    }
    if let pushedLabel { facts.append(.pushed(pushedLabel)) }
    if finishedDay == nil,
      let due = due(task.dueDate, isActive: task.status.isActive, now: now, timeZone: timeZone)
    {
      facts.append(due)
    }
    if let progress = TaskChecklistProgress(task, isFeatured: isFeatured) {
      facts.append(.init(.checklist, symbol: "checklist", text: progress.fraction))
    }
    if let list { facts.append(.list(list)) }
    if task.recurrence != nil { facts.append(.repeats) }
    return facts
  }

  /// What a row says about a task another one waits on: that it has been
  /// started and when it is due. A finished one says neither, because its
  /// circle already does.
  public static func dependency(
    _ task: LorvexTask, words: LorvexTaskFactWords, now: Date = Date(), timeZone: TimeZone
  ) -> [Self] {
    guard !task.status.isResolved else { return [] }
    return [
      task.status == .inProgress ? started(words) : nil,
      due(task.dueDate, isActive: task.status.isActive, now: now, timeZone: timeZone),
    ].compactMap { $0 }
  }

  var style: AnyShapeStyle {
    switch tone {
    case .quiet: AnyShapeStyle(LorvexDesign.Palette.taskMetadata)
    case .accent: AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.accent))
    case .dueSoon: AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.dueSoon))
    case .overdue: AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
    }
  }
}

extension LorvexTask {
  private var completionMoment: Date? {
    guard status == .completed, let completedAt else { return nil }
    return LorvexDateFormatters.iso8601Fractional.date(from: completedAt)
      ?? LorvexDateFormatters.iso8601.date(from: completedAt)
  }

  /// The day a completed task was completed on in `timeZone`, as a stored day.
  public func completionDay(timeZone: TimeZone) -> Date? {
    completionMoment.map { PlannedDayBridge.storageDate(forLocalInstant: $0, timeZone: timeZone) }
  }

  /// The local time for a row already grouped under its completion day.
  public func completionTime(timeZone: TimeZone) -> String? {
    completionMoment.map { LorvexDateFormatters.clockTime($0, timeZone: timeZone) }
  }

  /// "Completed · Dec 18, 2026 at 3:15 PM" for a completed task, else `nil`.
  public func completionLabel(timeZone: TimeZone) -> String? {
    guard status == .completed else { return nil }
    let moment = completionMoment.map { LorvexDateFormatters.dayAndClockTime($0, timeZone: timeZone) }
    return [status.localizedName, moment].compactMap { $0 }.joined(separator: " · ")
  }
}

/// The words of a task's facts, which each app supplies from its own strings.
public struct LorvexTaskFactWords: Sendable {
  public let started: String
  public let blocked: String
  public let handoff: @Sendable (LorvexTaskDelegationMarker) -> String
  public let hiddenUntil: @Sendable (String) -> String

  public init(
    started: String, blocked: String,
    handoff: @escaping @Sendable (LorvexTaskDelegationMarker) -> String,
    hiddenUntil: @escaping @Sendable (String) -> String
  ) {
    self.started = started
    self.blocked = blocked
    self.handoff = handoff
    self.hiddenUntil = hiddenUntil
  }
}

/// A task's facts on one quiet line, the same on every surface.
///
/// Facts wrap as whole units and are never cut. The length and the tags use
/// what room is left and drop from the end, whole. At the accessibility text
/// sizes nothing drops and the line wraps between words.
public struct LorvexTaskFactsLine: View {
  private let facts: [LorvexTaskFact]
  private let labels: [String]
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(_ facts: [LorvexTaskFact], labels: [String] = []) {
    self.facts = facts
    self.labels = labels
  }

  public var body: some View {
    if !facts.isEmpty || !labels.isEmpty {
      Group {
        if dynamicTypeSize.isAccessibilitySize {
          sentence
        } else {
          TaskMetadataLayout(spacing: Self.gap) {
            if !facts.isEmpty {
              LorvexFlowLayout(spacing: Self.gap, lineSpacing: LorvexDesign.Spacing.xxs) {
                ForEach(facts, id: \.kind, content: Self.factView)
              }
            }
            if !labels.isEmpty {
              LorvexWholeLabelsLine(labels, leadingSeparator: false, spacing: LorvexDesign.Spacing.sm)
            }
          }
        }
      }
      .font(Self.font)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    }
  }

  private static var font: Font {
    #if os(macOS)
      LorvexDesign.Typography.secondaryText
    #else
      .footnote
    #endif
  }

  private static var gap: CGFloat {
    #if os(macOS)
      LorvexDesign.Spacing.m
    #else
      LorvexDesign.Spacing.s
    #endif
  }

  // SwiftUI can ask ForEach for an item on its async render thread. Build it
  // from the fact alone, without capturing the view or reading its environment.
  nonisolated private static func factView(_ fact: LorvexTaskFact) -> some View {
    text(fact, wraps: false)
      // A list can have a name longer than the row.
      .lineLimit(fact.kind == .list ? 1 : nil)
      .truncationMode(.middle)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("task.fact.\(fact.kind.rawValue)")
  }

  /// A no-break space ties the symbol to its words.
  nonisolated private static func text(_ fact: LorvexTaskFact, wraps: Bool) -> Text {
    let symbol = Text(Image(systemName: fact.symbol))
    guard let label = fact.text else { return symbol.foregroundStyle(fact.style) }
    let words = Text(verbatim: wraps ? label : lorvexUnbreakable(label))
    return Text("\(symbol)\u{00A0}\(words)").monospacedDigit().foregroundStyle(fact.style)
  }

  private var sentence: Text {
    let items = facts.map { Self.text($0, wraps: true) } + labels.map { Text(verbatim: $0) }
    guard let first = items.first else { return Text(verbatim: "") }
    return items.dropFirst().reduce(first) { line, item in Text("\(line)\(Text(verbatim: "\u{00A0}·")) \(item)") }
  }
}

/// One or two children. The facts wrap first, then the length and the tags use
/// what remains. With no facts the labels have the full width. This avoids
/// probing every shorter `ViewThatFits` candidate at zero width when the full
/// set fits.
public struct TaskMetadataLayout: Layout {
  private let spacing: CGFloat

  public init(spacing: CGFloat) { self.spacing = spacing }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    guard let first = subviews.first else { return .zero }
    let lead = first.sizeThatFits(.init(width: proposal.width, height: nil))
    guard subviews.count > 1 else { return lead }
    let tail = subviews[1].sizeThatFits(remainder(of: proposal.width, after: lead.width))
    guard tail.width > 0 else { return lead }
    return CGSize(width: lead.width + spacing + tail.width, height: max(lead.height, tail.height))
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
    guard let first = subviews.first else { return }
    let offer = ProposedViewSize(width: bounds.width, height: nil)
    first.place(at: bounds.origin, proposal: offer)
    guard subviews.count > 1 else { return }
    let width = first.sizeThatFits(offer).width
    subviews[1].place(
      at: CGPoint(x: bounds.minX + width + spacing, y: bounds.minY),
      proposal: remainder(of: bounds.width, after: width))
  }

  private func remainder(of width: CGFloat?, after lead: CGFloat) -> ProposedViewSize {
    .init(width: width.map { max(0, $0 - lead - spacing) }, height: nil)
  }
}
