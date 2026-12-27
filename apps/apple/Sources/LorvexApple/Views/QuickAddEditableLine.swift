import LorvexCore
import SwiftUI

enum QuickAddDateField {
  case plan, deadline

  var label: String { self == .plan ? TaskDetailSentenceCopy.addWhen : TaskDetailSentenceCopy.addDue }
  var symbol: String { self == .plan ? "calendar" : "flag" }
  var identifier: String { self == .plan ? "workspace.quickAdd.day" : "workspace.quickAdd.due" }

  func canClear(_ reading: QuickAddReading) -> Bool {
    reading.canChooseDay && (self == .deadline || reading.original.startMinutes == nil)
  }

  func apply(_ date: Date?, to choices: inout MacCaptureChoices, reading: QuickAddReading) {
    switch self {
    case .plan: choices.chooseDay(date, for: reading.original, logicalDay: reading.logicalDay)
    case .deadline: choices.chooseDeadline(date, for: reading.original, logicalDay: reading.logicalDay)
    }
  }
}

struct QuickAddReading {
  let original: LorvexCaptureParse
  let resolved: LorvexCaptureParse
  let preview: LorvexCapturePreview
  let logicalDay: String
  let lists: [LorvexList]

  let hasDetails: Bool
  let defaultListID: String?
  var selectedListID: String? { resolved.listID ?? defaultListID }
  var listTitle: String {
    lists.first { $0.id == selectedListID }?.displayName ?? resolved.listName ?? TaskDetailSentenceCopy.addList
  }

  var canChooseDay: Bool { original.recurrence == nil }
  var day: Date? { date(for: .plan) }

  func date(for field: QuickAddDateField) -> Date? {
    let offset = field == .plan ? resolved.resolvedPlannedDayOffset : resolved.dueDayOffset
    return offset.flatMap {
      PlannedDayBridge.storageDate(forLogicalDay: logicalDay, addingDays: $0)
    }
  }
}

extension AppStore {
  func captureReading(
    _ text: String, corrections: MacCaptureChoices, destination: InlineCaptureDestination = .inbox,
    keepOriginalTitle: Bool = false
  ) -> QuickAddReading {
    let parsed = captureParse(text)
    let original = keepOriginalTitle ? LorvexCaptureParser.plainTitle(text) : parsed
    let today = logicalTodayDateString
    let result = corrections.resolved(original, logicalDay: today, destination: destination)
    return QuickAddReading(
      original: original, resolved: result,
      preview: LorvexCapturePreview(parse: result, logicalDay: today), logicalDay: today,
      lists: orderedLists, hasDetails: parsed.hasDetails, defaultListID: lists?.defaultListID)
  }
}

/// Keep the date and list controls visible while the sentence changes.
/// Recurring dates stay with the rule that owns them.
struct QuickAddEditableLine: View {
  let reading: QuickAddReading
  @Binding var corrections: MacCaptureChoices
  @Binding var editingDay: QuickAddDateField?
  let embedsCalendar: Bool

  var body: some View {
    let details = facts
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
        if reading.canChooseDay {
          dateButton(.plan)
          dateButton(.deadline)
        }
        if !reading.lists.isEmpty { listMenu }
      }
      if !details.isEmpty {
        LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
          ForEach(details) { word in
            HStack(spacing: LorvexDesign.Spacing.xs) {
              if let icon = word.systemImage { Image(systemName: icon).imageScale(.small).accessibilityHidden(true) }
              Text(userContent: word.label).lineLimitUnlessAccessibilitySize(1)
            }
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .frame(minHeight: CaptureChip.height)
          }
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("workspace.quickAdd.preview")
  }

  private var facts: [LorvexCapturePreview.Word] {
    reading.preview.words.filter { word in
      word.id != "list" && !(reading.canChooseDay && (word.id == "when" || word.id == "due"))
    }
  }

  @ViewBuilder private func dateButton(_ field: QuickAddDateField) -> some View {
    let date = reading.date(for: field)
    let empty = String(
      localized: "task_detail.picker.no_date", defaultValue: "No Date",
      table: "Localizable", bundle: LorvexL10n.bundle)
    let day = date.map { LorvexDayPhrase.phrase(for: $0, logicalDay: reading.logicalDay, position: .leading) }
    let title =
      field == .plan
      ? day ?? field.label
      : date.map {
        LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.deadline($0, logicalDay: reading.logicalDay))
      } ?? field.label
    let tint = field == .plan ? LorvexDesign.Palette.accent : LorvexDesign.Palette.dueSoon
    let button = Button {
      editingDay = editingDay == field ? nil : field
    } label: {
      CaptureChip(
        title, symbol: field.symbol, tint: date == nil ? LorvexDesign.Palette.neutral : tint, opensEditor: true)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(field.label)
    .accessibilityValue(day ?? empty)
    .accessibilityIdentifier(field.identifier)
    if embedsCalendar {
      button
    } else {
      let presented = Binding(
        get: { editingDay == field },
        set: { if !$0 && editingDay == field { editingDay = nil } })
      button.popover(isPresented: presented) {
        QuickAddDayPicker(field: field, reading: reading, corrections: $corrections, editingDay: $editingDay)
      }
    }
  }

  private var listMenu: some View {
    Menu {
      Picker(
        TaskDetailSentenceCopy.addList,
        selection: Binding(
          get: { reading.selectedListID },
          set: { id in
            guard let list = reading.lists.first(where: { $0.id == id }) else { return }
            corrections.chooseList(id: list.id, name: list.displayName, for: reading.original)
          }
        )
      ) {
        ForEach(reading.lists) { list in LorvexListMenuLabel(list: list).tag(Optional(list.id)) }
      }
      .pickerStyle(.inline)
    } label: {
      CaptureChip(reading.listTitle, symbol: "folder", tint: LorvexDesign.Palette.neutral, opensEditor: true)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .accessibilityLabel(TaskDetailSentenceCopy.addList)
    .accessibilityValue(Text(userContent: reading.listTitle))
    .accessibilityIdentifier("workspace.quickAdd.list")
  }
}

/// Keep the nonactivating Quick Capture panel key by expanding its
/// calendar inside the panel. A separate popover can dismiss the panel.
struct QuickAddDayPicker: View {
  let field: QuickAddDateField
  let reading: QuickAddReading
  @Binding var corrections: MacCaptureChoices
  @Binding var editingDay: QuickAddDateField?

  var inline = false

  private var selected: Date? { reading.date(for: field) }
  private var today: Date? { PlannedDayBridge.storageDate(forLogicalDay: reading.logicalDay) }

  var body: some View {
    Group {
      if inline, let today {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.l) {
          LorvexMiniMonth(selectedDay: selected ?? today, minDate: nil, history: nil, referenceDay: today) {
            choose($0)
          }
          .frame(width: 238)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
            Label(field.label, systemImage: field.symbol).fontWeight(.semibold)
              .padding(.leading, LorvexDesign.Spacing.s)
            shortcut(
              String(
                localized: "date_chip.today", defaultValue: "Today",
                table: "Localizable", bundle: LorvexL10n.bundle), offset: 0)
            shortcut(
              String(
                localized: "date_chip.tomorrow", defaultValue: "Tomorrow",
                table: "Localizable", bundle: LorvexL10n.bundle), offset: 1)
            shortcut(
              String(
                localized: "date_chip.next_week", defaultValue: "Next Week",
                table: "Localizable", bundle: LorvexL10n.bundle), offset: 7)
            if field.canClear(reading), selected != nil {
              Divider()
              Button {
                choose(nil)
              } label: {
                Label(
                  String(
                    localized: "date_chip.clear", defaultValue: "Clear Date",
                    table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "xmark.circle"
                )
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier("lorvex.dateChip.clear")
            }
          }
          .font(LorvexDesign.Typography.secondaryText)
        }
      } else {
        LorvexDateChipPopover(
          date: selected, includesTime: false, minDate: nil, history: nil,
          referenceDay: today, onClear: field.canClear(reading) ? { choose(nil) } : nil,
          onSet: { choose($0) })
      }
    }
    .environment(\.timeZone, .gmt)
  }

  @ViewBuilder private func shortcut(_ title: String, offset: Int) -> some View {
    if let day = PlannedDayBridge.storageDate(forLogicalDay: reading.logicalDay, addingDays: offset) {
      Button {
        choose(day)
      } label: {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          Text(title).fontWeight(.medium)
          Spacer(minLength: 0)
          Text(LorvexDateFormatters.string(day, template: "MMMd", timeZone: .gmt))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .frame(minHeight: 30)
        .background(
          selected == day ? Color.accentColor.opacity(0.12) : LorvexDesign.Palette.insetFill,
          in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(selected == day ? .isSelected : [])
    }
  }

  private func choose(_ date: Date?) {
    field.apply(date, to: &corrections, reading: reading)
    editingDay = nil
  }
}
