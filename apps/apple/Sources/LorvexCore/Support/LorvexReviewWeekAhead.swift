import SwiftUI

/// A week review's look at the seven days after today, shown while the review
/// is of the current week: each day that has something on it, with its
/// all-day events first, timed events and tasks in time order, and untimed
/// tasks last. Events have a calendar-colored bar and tasks a dot, each task opening when
/// tapped. Each item shows only its start time, which is what a look across a
/// week needs, so the titles keep the row's width; an event that began on an
/// earlier day shows when it ends ("Until 1:30 AM"). A day shows its first
/// ``itemsPerDay`` items and can expand in place, each item as a
/// ``LorvexReviewAheadRow``. An empty week reads one quiet line saying so.
///
/// In compact layouts the date sits above its items, leaving the row width
/// for the title and time. Larger layouts stack the date from `.xxLarge` up
/// (``SwiftUI/DynamicTypeSize/stacksTimeColumn``). The section's
/// identifier names it; a day appends its key, a task row the task id, and
/// the empty line "empty".
public struct LorvexReviewWeekAhead: View {
  /// Builds the platform's inspector inside the clicked event row's popover.
  public typealias EventPreview = @MainActor (CalendarTimelineEvent, String) -> AnyView

  public struct Words {
    public var label: String
    public var emptyLine: String
    public var allDay: String
    /// "Mon, Oct 5" for a day key.
    public var dayLabel: (String) -> String
    /// "2 more": a day's items past the listed ones.
    public var moreLine: (Int) -> String
    /// A start and optional end in minutes after midnight ("9:00 – 9:30");
    /// the section passes only a start ("9:00 AM").
    public var timeRange: (Int, Int?) -> String

    public init(
      label: String, emptyLine: String, allDay: String, dayLabel: @escaping (String) -> String,
      moreLine: @escaping (Int) -> String, timeRange: @escaping (Int, Int?) -> String
    ) {
      self.label = label
      self.emptyLine = emptyLine
      self.allDay = allDay
      self.dayLabel = dayLabel
      self.moreLine = moreLine
      self.timeRange = timeRange
    }
  }

  /// How many of a day's events and tasks are listed before the rest are
  /// counted.
  public static let itemsPerDay = 4

  private let days: [LorvexAgendaDay]
  private let words: Words
  private let identifier: String
  private let eventPreview: EventPreview?
  private let openTask: (String) -> Void

  public init(
    days: [LorvexAgendaDay], words: Words, identifier: String, eventPreview: EventPreview? = nil,
    openTask: @escaping (String) -> Void
  ) {
    self.days = days
    self.words = words
    self.identifier = identifier
    self.eventPreview = eventPreview
    self.openTask = openTask
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      LorvexPageLabel(words.label)
      if days.isEmpty {
        Text(words.emptyLine)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("\(identifier).empty")
      } else {
        ForEach(days) { day in
          WeekAheadDay(
            key: day.key, items: day.reviewItems, words: words, identifier: identifier,
            openTask: openTask, eventPreview: eventPreview)
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier)
  }
}

private struct WeekAheadDay: View {
  let key: String
  let items: [LorvexTodayTimelineItem]
  let words: LorvexReviewWeekAhead.Words
  let identifier: String
  let openTask: (String) -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif
  /// ``LorvexDesign/TextColumn/reviewDay`` scaled with the text.
  @ScaledMetric(relativeTo: .subheadline) private var dayColumnWidth = LorvexDesign.TextColumn.reviewDay
  let eventPreview: LorvexReviewWeekAhead.EventPreview?
  @State private var inspectedEventID: String?
  @State private var hoveredRowID: String?
  @State private var expanded = false

  private var stacksDate: Bool {
    #if os(iOS)
      if horizontalSizeClass == .compact { return true }
    #endif
    return dynamicTypeSize.stacksTimeColumn
  }

  var body: some View {
    let previewCount = LorvexReviewWeekAhead.itemsPerDay
    let content = VStack(alignment: .leading, spacing: 0) {
      ForEach(items.prefix(expanded ? items.count : previewCount)) { item in
        switch item.kind {
        case .event(let event): eventRow(event, dayKey: key)
        case .task(let task): taskRow(task, dayKey: key)
        case .now: EmptyView()
        }
      }
      if items.count > previewCount {
        Button {
          lorvexAnimated(LorvexDesign.Motion.quick) { expanded.toggle() }
        } label: {
          Label(expanded ? ReviewPlanCopy.less : words.moreLine(items.count - previewCount),
            systemImage: expanded ? "chevron.up" : "chevron.down")
            .padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityValue(words.dayLabel(key))
        .accessibilityIdentifier("\(identifier).\(key).more")
      }
    }
    Group {
      if stacksDate {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          dayLabel(key)
          content
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          dayLabel(key)
            .frame(minWidth: dayColumnWidth, alignment: .leading)
          content
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("\(identifier).\(key)")
  }

  private func dayLabel(_ key: String) -> some View {
    Text(words.dayLabel(key))
      .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
      .foregroundStyle(.secondary)
      // Level with the first item's title, which sits a row's padding down.
      .padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))
  }

  @ViewBuilder
  private func eventRow(_ event: CalendarTimelineEvent, dayKey: String) -> some View {
    let id = "\(identifier).\(dayKey).event.\(event.id)"
    let row = LorvexReviewAheadRow(mark: .event(LorvexDesign.Palette.eventTint(event.color)),
      title: event.title, time: eventTime(event, dayKey: dayKey))
    if let eventPreview {
      let presented = Binding(
        get: { inspectedEventID == event.id },
        set: { if !$0 && inspectedEventID == event.id { inspectedEventID = nil } }
      )
      rowButton(id: id, action: { inspectedEventID = event.id }) { row }
        #if os(watchOS)
          .sheet(isPresented: presented) { eventPreview(event, dayKey) }
        #else
          .popover(isPresented: presented) { eventPreview(event, dayKey) }
        #endif
        .onDisappear { if inspectedEventID == event.id { inspectedEventID = nil } }
    } else {
      row.accessibilityElement(children: .combine).accessibilityIdentifier(id)
    }
  }

  private func taskRow(_ task: LorvexTask, dayKey: String) -> some View {
    rowButton(id: "\(identifier).\(task.id)", action: { openTask(task.id) }) {
      LorvexReviewAheadRow(mark: .task, title: task.title,
        time: task.time(on: dayKey).map { words.timeRange($0.lowerBound, nil) })
    }
  }

  private func rowButton(id: String, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
    Button(action: action) {
      label()
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .background {
          if hoveredRowID == id {
            RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
              .fill(LorvexDesign.Palette.hoverFill)
          }
        }
        .contentShape(Rectangle())
        .padding(.horizontal, -LorvexDesign.Spacing.s)
    }
    .buttonStyle(.plain)
    #if os(macOS) || os(iOS)
      .onHover { inside in
        if inside {
          hoveredRowID = id
        } else if hoveredRowID == id {
          hoveredRowID = nil
        }
      }
    #endif
    .accessibilityIdentifier(id)
  }

  private func eventTime(_ event: CalendarTimelineEvent, dayKey: String) -> String {
    event.listTimeLabel(on: dayKey) { start, _ in words.timeRange(start, nil) } ?? words.allDay
  }
}
