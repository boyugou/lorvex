import LorvexCore
import SwiftUI

struct QuickAddReading {
  let original: LorvexCaptureParse
  let resolved: LorvexCaptureParse
  let preview: LorvexCapturePreview
  let logicalDay: String
  let lists: [LorvexList]

  var hasDetails: Bool { original.hasDetails }
  var canChooseDay: Bool { original.recurrence == nil && original.resolvedPlannedDayOffset != nil }
  var day: Date? {
    resolved.resolvedPlannedDayOffset.flatMap {
      PlannedDayBridge.storageDate(forLogicalDay: logicalDay, addingDays: $0)
    }
  }
}

extension AppStore {
  func captureReading(_ text: String, corrections: LorvexCaptureCorrections) -> QuickAddReading {
    let original = captureParse(text)
    let today = logicalTodayDateString
    let result = corrections.resolved(original, logicalDay: today)
    return QuickAddReading(
      original: original, resolved: result,
      preview: LorvexCapturePreview(parse: result, logicalDay: today), logicalDay: today,
      lists: original.listID == nil ? [] : orderedLists)
  }
}

/// Menus replace their facts in place. A cleared plan remains a control
/// even when the sentence has no other metadata.
struct QuickAddEditableLine: View {
  let reading: QuickAddReading
  @Binding var corrections: LorvexCaptureCorrections
  @Binding var editingDay: Bool
  let embedsCalendar: Bool

  var body: some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.s, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
      Text(reading.preview.addsLine)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(minHeight: 24)
      if reading.canChooseDay {
        dayButton
      }
      ForEach(reading.preview.words) { word in
        if word.id == "list" {
          listMenu(word.label)
        } else if word.id != "when" || !reading.canChooseDay {
          Text(verbatim: word.label)
            .font(LorvexDesign.Typography.secondaryText.weight(.medium))
            .foregroundStyle(word.role == .plan ? Color.secondary : LorvexDesign.Palette.textTint(word.tint))
            .lineLimitUnlessAccessibilitySize(1)
            .frame(minHeight: 24)
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("workspace.quickAdd.preview")
  }

  @ViewBuilder private var dayButton: some View {
    let title =
      reading.preview.words.first { $0.id == "when" }?.label
      ?? String(
        localized: "task_detail.picker.no_date", defaultValue: "No Date",
        table: "Localizable", bundle: LorvexL10n.bundle)
    let button = Button {
      editingDay.toggle()
    } label: {
      control(title, symbol: "calendar", tint: reading.day == nil ? .secondary : .accentColor)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(TaskDetailSentenceCopy.addWhen)
    .accessibilityValue(title)
    .accessibilityIdentifier("workspace.quickAdd.day")
    if embedsCalendar {
      button
    } else {
      button.popover(isPresented: $editingDay) {
        QuickAddDayPicker(reading: reading, corrections: $corrections, editingDay: $editingDay)
      }
    }
  }

  private func listMenu(_ title: String) -> some View {
    Menu {
      Picker(
        TaskDetailSentenceCopy.addList,
        selection: Binding(
          get: { reading.resolved.listID },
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
      control(title, symbol: "tray", tint: .primary)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .accessibilityLabel(TaskDetailSentenceCopy.addList)
    .accessibilityValue(Text(userContent: title))
    .accessibilityIdentifier("workspace.quickAdd.list")
  }

  private func control(_ title: String, symbol: String, tint: Color) -> some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      Image(systemName: symbol)
      Text(userContent: title).lineLimit(1).truncationMode(.middle)
      Image(systemName: "chevron.down").imageScale(.small)
    }
    .font(LorvexDesign.Typography.secondaryText.weight(.medium))
    .foregroundStyle(tint)
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .frame(minHeight: 24)
    .background(tint.opacity(0.07), in: Capsule())
    .contentShape(Capsule())
  }
}

/// Keep the nonactivating Quick Capture panel key by expanding its
/// calendar inside the panel. A separate popover can dismiss the panel.
struct QuickAddDayPicker: View {
  let reading: QuickAddReading
  @Binding var corrections: LorvexCaptureCorrections
  @Binding var editingDay: Bool

  var inline = false

  private var today: Date? { PlannedDayBridge.storageDate(forLogicalDay: reading.logicalDay) }

  var body: some View {
    Group {
      if inline, let today {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.l) {
          LorvexMiniMonth(selectedDay: reading.day ?? today, minDate: nil, history: nil, referenceDay: today) {
            choose($0)
          }
          .frame(width: 238)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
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
            if reading.original.startMinutes == nil, reading.day != nil {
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
          date: reading.day, includesTime: false, minDate: nil, history: nil,
          referenceDay: today, onClear: reading.original.startMinutes == nil ? { choose(nil) } : nil,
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
          reading.day == day ? Color.accentColor.opacity(0.12) : LorvexDesign.Palette.insetFill,
          in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(reading.day == day ? .isSelected : [])
    }
  }

  private func choose(_ date: Date?) {
    corrections.chooseDay(date, for: reading.original, logicalDay: reading.logicalDay)
    editingDay = false
  }
}
