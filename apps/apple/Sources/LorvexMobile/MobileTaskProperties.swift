import LorvexCore
import SwiftUI

/// A task field the iPhone task detail can open on its own.
enum MobileTaskField: String, Identifiable, CaseIterable {
  case doOn, estimate, due, list, priority
  case recurrence = "repeat"
  case tags, waitsOn, hideUntil
  var id: String { rawValue }

  /// The field a line of a task's shared text names.
  init(_ field: LorvexTaskShareField) {
    switch field {
    case .doOn: self = .doOn
    case .estimate: self = .estimate
    case .due: self = .due
    case .list: self = .list
    case .priority: self = .priority
    case .recurrence: self = .recurrence
    case .tags: self = .tags
    case .hideUntil: self = .hideUntil
    }
  }
}

/// The task's fields as the iPhone task detail lists them, matching the macOS
/// inspector: active tasks always lead with When. Set fields follow in planning order (when
/// and for how long, the deadline, where it belongs and how urgent it is, then
/// how it repeats, is tagged, and hides), and the unset fields in the same
/// order for the Add menu. Days are named by the same rules
/// (``LorvexDayPhrase``), each naming its own day, since a row stands alone
/// and has no planned day before it to say "the same day" about. A hide-until day that has arrived hides
/// nothing, so it is offered again instead of listed. The tasks a task waits
/// on have their own section, so Waits on is only ever an addition.
struct MobileTaskProperties: Equatable {
  struct Row: Identifiable, Equatable {
    let field: MobileTaskField
    /// The value as plain text.
    let value: String
    /// The parts of a value that is a list (a task's tags); nil for a value
    /// that is one phrase.
    var items: [String]? = nil
    var tint: Tint?
    var id: String { field.rawValue }

    /// The value as the detail draws it. A list's parts stay whole and each
    /// dot stays with the part before it, so a row that wraps breaks after a
    /// dot and never starts a line with one.
    var displayValue: String {
      items.map { lorvexDotJoined($0.map(lorvexUnbreakable)) } ?? value
    }
  }

  enum Tint: Equatable { case overdue, soon, high }

  var rows: [Row]
  var additions: [MobileTaskField]

  /// - Parameters:
  ///   - listName: the task's list name, or `nil` when it has none.
  ///   - logicalDay: the product's logical today, `yyyy-MM-dd`.
  init(task: LorvexTask, listName: String?, logicalDay: String) {
    typealias Copy = MobileTaskPropertyCopy
    var rows: [Row] = []
    var additions: [MobileTaskField] = []
    func field(_ field: MobileTaskField, _ value: String?, items: [String]? = nil, tint: Tint? = nil) {
      if let value {
        rows.append(Row(field: field, value: value, items: items, tint: tint))
      } else {
        additions.append(field)
      }
    }
    // A planned day after a deadline that has not passed yet says so.
    let isAfterDeadline =
      task.status.isActive
      && LorvexDayPhrase.isPlannedAfterDeadline(
        planned: task.plannedDate, due: task.dueDate, logicalDay: logicalDay)
    field(
      .doOn,
      task.plannedDate.map { planned in
        let day = LorvexDayPhrase.phrase(for: planned, logicalDay: logicalDay, position: .leading)
        let when = task.plannedTime.map { Copy.day(day, at: $0) } ?? day
        return isAfterDeadline ? LorvexDayPhrase.afterDeadline(when) : when
      }
        ?? (task.status.isActive
          ? String(
            localized: "task_detail.metadata.set_date", defaultValue: "Set Date", table: "Localizable",
            bundle: MobileL10n.bundle) : nil),
      tint: isAfterDeadline ? .soon : nil)
    field(.estimate, task.estimatedMinutes.flatMap { $0 > 0 ? LorvexDurationFormat.minutes($0) : nil })
    if let due = task.dueDate {
      let offset = lorvexDayOffset(from: logicalDay, to: due)
      // A finished task's deadline is history: no urgency tint, no lateness count.
      let tint: Tint? =
        task.status.isActive ? offset.map { $0 < 0 ? .overdue : ($0 <= 1 ? .soon : nil) } ?? nil : nil
      let day = Self.sentenceCased(
        LorvexDayPhrase.due(
          due, plannedDay: nil, logicalDay: logicalDay, countsLateness: task.status.isActive))
      field(.due, day, tint: tint)
    } else {
      field(.due, nil)
    }
    field(.list, listName)
    field(
      .priority, task.priority == .p2 ? nil : task.priority.localizedName,
      tint: task.priority == .p1 ? .high : nil)
    field(.recurrence, task.recurrence?.localizedCadence(anchorDay: task.recurrenceAnchorDay(logicalDay: logicalDay)))
    field(.tags, task.tags.isEmpty ? nil : task.tags.joined(separator: " · "), items: task.tags)
    if task.dependsOn.isEmpty { additions.append(.waitsOn) }
    let hiddenUntil = task.availableFrom.flatMap {
      (lorvexDayOffset(from: logicalDay, to: $0) ?? 1) > 0 ? $0 : nil
    }
    field(
      .hideUntil,
      hiddenUntil.map {
        Self.sentenceCased(LorvexDayPhrase.phrase(for: $0, logicalDay: logicalDay, position: .inline))
      })
    self.rows = rows
    self.additions = additions
  }

  /// A phrase written to follow other words ("the same day") as it reads
  /// standing alone in a row ("The same day"), capitalized by the rules of
  /// the app's language (Turkish "i" becomes "İ"). Scripts without case are
  /// unchanged.
  static func sentenceCased(_ phrase: String, locale: Locale = LorvexClockFormat.displayLocale) -> String {
    guard let first = phrase.first else { return phrase }
    return String(first).uppercased(with: locale) + phrase.dropFirst()
  }
}

/// Compare the plan with the deadline when both fit. Keep each editor
/// independently reachable, including when the two dates are the same.
struct MobileTaskPropertiesSection: View {
  let properties: MobileTaskProperties
  let edit: (MobileTaskField) -> Void
  var addNotes: (() -> Void)?
  var addChecklist: (() -> Void)?
  var addReminder: (() -> Void)?

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// The icon column grows with the text so a large glyph never runs into
  /// the field name beside it.
  @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 24

  var body: some View {
    let plan = properties.rows.first { $0.field == .doOn }
    let deadline = properties.rows.first { $0.field == .due }
    let paired = plan != nil && deadline != nil && !dynamicTypeSize.isAccessibilitySize
    Section {
      if paired, let plan, let deadline {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.m) {
            dateButton(plan)
            Divider()
            dateButton(deadline)
          }
          .fixedSize(horizontal: false, vertical: true)
          VStack(spacing: LorvexDesign.Spacing.xs) {
            fieldButton(plan, paired: true)
            Divider()
            fieldButton(deadline, paired: true)
          }
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
      }
      ForEach(properties.rows) { row in
        if !paired || (row.field != .doOn && row.field != .due) {
          fieldButton(row)
        }
      }
      if !properties.additions.isEmpty || addsContent {
        additions
          .listRowInsets(
            EdgeInsets(top: 0, leading: LorvexDesign.Spacing.m, bottom: 0, trailing: LorvexDesign.Spacing.s))
      }
    }
  }

  private func dateButton(_ row: MobileTaskProperties.Row) -> some View {
    let tint = color(row.tint)
    return Button {
      edit(row.field)
    } label: {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        HStack(spacing: LorvexDesign.Spacing.sm) {
          Image(systemName: MobileTaskPropertyCopy.systemImage(row.field))
            .accessibilityHidden(true)
          Text(MobileTaskPropertyCopy.label(row.field))
        }
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .foregroundStyle(Color.primary.opacity(0.72))
        Text(row.displayValue)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(tint?.mix(with: .primary, by: 0.32) ?? Color.primary)
      }
      .fixedSize(horizontal: true, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("task.detail.row.\(row.id)")
  }

  private func fieldButton(_ row: MobileTaskProperties.Row, paired: Bool = false) -> some View {
    Button {
      edit(row.field)
    } label: {
      rowLabel(row)
        .frame(minHeight: paired ? 44 : nil)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("task.detail.row.\(row.id)")
  }

  private var addsContent: Bool { addNotes != nil || addChecklist != nil || addReminder != nil }

  private func rowLabel(_ row: MobileTaskProperties.Row) -> some View {
    let tint = color(row.tint)
    let icon = Image(systemName: MobileTaskPropertyCopy.systemImage(row.field))
      .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
      .font(LorvexDesign.Typography.secondaryText)
      .frame(width: iconWidth)
      .accessibilityHidden(true)
    let name = Text(MobileTaskPropertyCopy.label(row.field))
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(Color.primary.opacity(0.72))
    // Keep the alert color on the glyph. Blend toward the system text
    // color for small text on both light and dark list backgrounds.
    let value = Text(row.displayValue)
      .foregroundStyle(tint?.mix(with: .primary, by: 0.32) ?? Color.primary)
      .fontWeight(tint == nil ? .regular : .medium)
    return ViewThatFits(in: .horizontal) {
      if !dynamicTypeSize.isAccessibilitySize {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          icon
          name
          Spacer(minLength: LorvexDesign.Spacing.m)
          value
        }
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          icon; name
        }
        value.fixedSize(horizontal: false, vertical: true)
      }
    }
    .font(LorvexDesign.Typography.primaryText)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
  }

  private var additions: some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      addMenu
      if !dynamicTypeSize.isAccessibilitySize {
        if let addNotes {
          shortcut(MobileTaskNotesSection.title, "note.text", "notes", addNotes)
        }
        if let addChecklist {
          shortcut(MobileTaskPropertyCopy.checklist, "checklist", "checklist", addChecklist)
        }
        if let addReminder {
          shortcut(MobileTaskPropertyCopy.reminder, "bell", "reminder", addReminder)
        }
      }
    }
    .buttonStyle(.plain)
  }

  private func shortcut(_ title: String, _ symbol: String, _ id: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .labelStyle(.iconOnly)
        .foregroundStyle(Color.primary.opacity(0.78))
        .frame(minWidth: 44, minHeight: 48)
        .contentShape(Rectangle())
    }
    .help(title)
    .accessibilityIdentifier("task.detail.quick.\(id)")
  }

  private var addMenu: some View {
    Menu {
      ForEach(properties.additions) { field in
        Button(MobileTaskPropertyCopy.label(field), systemImage: MobileTaskPropertyCopy.systemImage(field)) {
          edit(field)
        }
      }
      if addsContent { Divider() }
      if let addNotes {
        Button(MobileTaskNotesSection.title, systemImage: "note.text", action: addNotes)
      }
      if let addChecklist {
        Button(MobileTaskPropertyCopy.checklist, systemImage: "checklist", action: addChecklist)
      }
      if let addReminder {
        Button(MobileTaskPropertyCopy.reminder, systemImage: "bell", action: addReminder)
      }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "plus.circle.fill")
          .frame(width: iconWidth)
          .accessibilityHidden(true)
        Text(MobileTaskPropertyCopy.addDetail)
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .frame(minHeight: 48)
      .contentShape(Rectangle())
    }
    .foregroundStyle(.tint)
    .accessibilityIdentifier("task.detail.add")
  }

  private func color(_ tint: MobileTaskProperties.Tint?) -> Color? {
    switch tint {
    case .overdue: LorvexDesign.Palette.overdue
    case .soon: LorvexDesign.Palette.dueSoon
    case .high: LorvexDesign.Palette.priorityHigh
    case nil: nil
    }
  }
}

/// The words of the iPhone task detail's fields, sharing the macOS keys.
enum MobileTaskPropertyCopy {
  static func label(_ field: MobileTaskField) -> String {
    switch field {
    case .doOn:
      String(localized: "task_detail.add.when", defaultValue: "When", table: "Localizable", bundle: MobileL10n.bundle)
    case .estimate:
      LorvexTaskFieldChoices.estimateTitle
    case .due:
      String(localized: "task_detail.add.due", defaultValue: "Due", table: "Localizable", bundle: MobileL10n.bundle)
    case .list:
      String(localized: "task_detail.add.list", defaultValue: "List", table: "Localizable", bundle: MobileL10n.bundle)
    case .priority:
      String(
        localized: "task_detail.add.priority", defaultValue: "Priority", table: "Localizable", bundle: MobileL10n.bundle
      )
    case .recurrence:
      String(
        localized: "task_detail.add.repeat", defaultValue: "Repeat", table: "Localizable", bundle: MobileL10n.bundle)
    case .tags:
      String(localized: "task_detail.add.tag", defaultValue: "Tags", table: "Localizable", bundle: MobileL10n.bundle)
    case .waitsOn:
      String(
        localized: "task_detail.add.waits_on", defaultValue: "Waits on", table: "Localizable", bundle: MobileL10n.bundle
      )
    case .hideUntil:
      String(
        localized: "task_detail.add.hide_until", defaultValue: "Hide until", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }

  /// The field's icon, the same symbol the macOS inspector draws.
  static func systemImage(_ field: MobileTaskField) -> String {
    switch field {
    case .doOn: "calendar"
    case .estimate: "hourglass"
    case .due: "flag"
    case .list: "list.bullet"
    case .priority: "exclamationmark.circle"
    case .recurrence: "repeat"
    case .tags: "tag"
    case .waitsOn: "arrow.triangle.branch"
    case .hideUntil: "eye.slash"
    }
  }

  static var addDetail: String {
    String(
      localized: "task_detail.add.menu", defaultValue: "Add Detail", table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var checklist: String {
    String(
      localized: "task_detail.section.checklist", defaultValue: "Checklist", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
  static var assistantContext: String {
    String(
      localized: "task_detail.section.assistant_context", defaultValue: "Assistant Context", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
  static var reminder: String {
    String(
      localized: "task_detail.add.reminder", defaultValue: "Reminder", table: "Localizable", bundle: MobileL10n.bundle)
  }

  /// A planned day with the task's time on it: "Today, 9:45 – 10:30 AM".
  static func day(_ day: String, at time: Range<Int>) -> String {
    let range = lorvexClockRangeLabel(startMinutes: time.lowerBound, endMinutes: time.upperBound)
    return String(
      localized: "task_detail.do_on.day_time", defaultValue: "\(day), \(range)",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
}
