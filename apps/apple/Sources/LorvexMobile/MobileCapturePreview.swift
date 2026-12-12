import LorvexCore
import SwiftUI

extension MobileStore {
  /// Read one capture line against the user's lists and the logical today.
  func captureParse(_ text: String) -> LorvexCaptureParse {
    LorvexCaptureParser.parse(
      text,
      lists: (lists?.lists ?? []).map(LorvexCaptureParser.ListOption.init(list:)),
      today: logicalTodayString)
  }

  /// A storage-frame day `offset` days after the logical today.
  func captureStorageDate(daysFromLogicalToday offset: Int) throws -> Date {
    guard let date = PlannedDayBridge.storageDate(forLogicalDay: logicalTodayString, addingDays: offset)
    else {
      throw LorvexCoreError.unsupportedOperation("Couldn't compute a date from the configured logical day.")
    }
    return date
  }

  /// The sheet and the write use the same rule for each pasted line. An
  /// explicit day or repeat schedule owns its day. A bare time can move
  /// from its implicit today to the selected day without losing its time.
  func plannedCapture(_ parsed: LorvexCaptureParse) -> LorvexCaptureParse {
    guard parsed.acceptsCaptureDay, let day = captureDraft.defaultPlannedDate else { return parsed }
    var result = parsed
    result.plannedDayOffset = lorvexDayOffset(from: logicalTodayString, to: day)
    return result
  }

  /// The task a capture line creates. Recognized details become fields and
  /// leave the title; the typed line is kept as the raw input when it carried
  /// any. With no selected day or time, a plain line stays undated.
  func captureTaskDraft(line: String, notes: String, keepOriginalTitle: Bool = false) throws -> TaskCreateDraft {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    let parse = plannedCapture(keepOriginalTitle ? LorvexCaptureParser.plainTitle(trimmed) : captureParse(trimmed))
    var draft = TaskCreateDraft(title: parse.title, notes: notes)
    draft.listID = parse.listID ?? captureDraft.defaultListID
    draft.priority = parse.priority ?? draft.priority
    draft.estimatedMinutes = parse.estimatedMinutes
    draft.tags = parse.tags.isEmpty ? nil : parse.tags
    draft.rawInput = parse.hasDetails ? trimmed : nil
    if let offset = parse.resolvedPlannedDayOffset {
      draft.plannedDate = try captureStorageDate(daysFromLogicalToday: offset)
    }
    draft.plannedTime = parse.plannedTime
    if let offset = parse.resolvedDueDayOffset {
      draft.dueDate = try captureStorageDate(daysFromLogicalToday: offset)
    }
    draft.recurrence = parse.recurrence
    return draft
  }

  /// The preview the capture sheet shows under the title while the user types.
  /// Empty when the line carries no details, so a plain title shows nothing.
  func capturePreview(_ text: String) -> LorvexCapturePreview {
    capturePreview(captureParse(text))
  }

  func capturePreview(_ line: LorvexCaptureParse) -> LorvexCapturePreview {
    LorvexCapturePreview(parse: plannedCapture(line), logicalDay: logicalTodayString)
  }
}

extension LorvexCaptureParse {
  var acceptsCaptureDay: Bool { plannedDayOffset == nil && recurrence == nil }
}

/// The line under the capture title: "Adds “Call the caterer”" and the
/// recognized details as tinted words, so the user sees what Add will create.
struct MobileCapturePreviewLine: View {
  let preview: LorvexCapturePreview
  /// The day button already names the selected day for a bare time.
  let showsDay: Bool

  var body: some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
      Text(preview.addsLine)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .lineLimitUnlessAccessibilitySize(1)
      ForEach(preview.words.filter { showsDay || $0.id != "when" }) { word in
        LorvexCapturePreviewWordView(
          word: word, horizontalPadding: LorvexDesign.Spacing.sm,
          verticalPadding: LorvexDesign.Spacing.xxs, washOpacity: 0.12)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("mobileCapture.preview")
  }
}

/// The relative day names the task field editor offers as quick choices.
enum MobileCaptureCopy {
  static var today: String {
    String(
      localized: "date.relative.today", defaultValue: "Today", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var tomorrow: String {
    String(
      localized: "date.relative.tomorrow", defaultValue: "Tomorrow", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
}
