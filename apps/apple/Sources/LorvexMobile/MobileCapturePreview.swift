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
  func plannedCapture(_ parsed: LorvexCaptureParse, day: Date?) -> LorvexCaptureParse {
    guard parsed.acceptsCaptureDay, let day else { return parsed }
    var result = parsed
    result.plannedDayOffset = lorvexDayOffset(from: logicalTodayString, to: day)
    return result
  }

  /// The task a capture line creates. Recognized details become fields and
  /// leave the title; the typed line is kept as the raw input when it carried
  /// any. With no selected day or time, a plain line stays undated.
  func captureTaskDraft(line: String, notes: String, keepOriginalTitle: Bool = false) throws -> TaskCreateDraft {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    let parse = plannedCapture(
      keepOriginalTitle ? LorvexCaptureParser.plainTitle(trimmed) : captureParse(trimmed),
      day: captureDraft.defaultPlannedDate)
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
    LorvexCapturePreview(
      parse: plannedCapture(line, day: captureDraft.defaultPlannedDate), logicalDay: logicalTodayString)
  }

  /// The same choices as the write, including fallback values on plain lines.
  /// Read the displayed draft so a closing sheet keeps its destinations.
  func batchPreview(_ text: String, draft: MobileCaptureDraft) -> LorvexCapturePreview {
    let parse = draft.keepsOriginalTitle ? LorvexCaptureParser.plainTitle(text) : captureParse(text)
    let list = lists?.lists.first { $0.id == draft.defaultListID && !$0.isArchived }
    return LorvexCapturePreview(
      parse: plannedCapture(parse, day: draft.defaultPlannedDate), logicalDay: logicalTodayString,
      defaultListName: list?.displayName ?? LorvexListNaming.localizedInboxName)
  }
}

extension LorvexCaptureParse {
  var acceptsCaptureDay: Bool { plannedDayOffset == nil && recurrence == nil }
}

/// Keep the sentence editable in one place. Show its interpretation at a
/// glance, with the exact title available on demand. For a paste, don't
/// parse the whole clipboard every time the insertion point moves.
struct MobileCaptureSummary: View {
  let lines: [String]
  let preview: LorvexCapturePreview
  let showsDayPicker: Bool
  let previewLine: (String) -> LorvexCapturePreview
  @Binding var keepsOriginalTitle: Bool
  @State private var expanded = false

  private var isBatch: Bool { lines.count > 1 }
  private var details: [LorvexCapturePreview.Word] {
    preview.words.filter { !showsDayPicker || $0.id != "when" }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if isBatch || !details.isEmpty {
        DisclosureGroup(isExpanded: $expanded) {
          if isBatch {
            LazyVStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
              ForEach(lines.indices, id: \.self) { index in
                batchRow(index)
              }
            }
            .padding(.vertical, LorvexDesign.Spacing.s)
          } else {
            Text(preview.addsLine)
              .font(.subheadline.weight(.medium))
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        } label: {
          Group {
            if isBatch {
              Label {
                Text(verbatim: "\(MobileDestination.tasks.title) (\(lines.count.formatted()))")
              } icon: {
                Image(systemName: "checklist")
              }
              .font(.subheadline.weight(.medium))
            } else {
              MobileCaptureFacts(words: details)
            }
          }
          .frame(minHeight: 44)
          .contentShape(Rectangle())
        }
        .tint(Color.primary.opacity(0.65))
        .accessibilityIdentifier("mobileCapture.preview")
      }
      literalOption
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .background(LorvexDesign.Palette.card, in: RoundedRectangle(
      cornerRadius: LorvexDesign.Radius.m + LorvexDesign.Spacing.xs, style: .continuous))
    .onChange(of: isBatch) { expanded = false }
    .onChange(of: keepsOriginalTitle) { expanded = false }
  }

  private var literalOption: some View {
    Button { keepsOriginalTitle.toggle() } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: keepsOriginalTitle ? "checkmark.circle.fill" : "circle")
          .font(.body)
          .foregroundStyle(keepsOriginalTitle ? Color.accentColor : .secondary)
        Text(LorvexCaptureTitleToggle.title)
          .font(.subheadline)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(Color.primary.opacity(keepsOriginalTitle ? 1 : 0.74))
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityRepresentation {
      Toggle(LorvexCaptureTitleToggle.title, isOn: $keepsOriginalTitle)
        .accessibilityIdentifier("capture.keepOriginalTitle")
    }
  }

  private func batchRow(_ index: Int) -> some View {
    let line = lines[index]
    let result = previewLine(line)
    return HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Text(verbatim: (index + 1).formatted())
        .monospacedDigit()
        .foregroundStyle(.secondary)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(userContent: result.title)
          .fixedSize(horizontal: false, vertical: true)
        MobileCaptureFacts(words: result.words)
      }
    }
    .font(.subheadline)
    .accessibilityElement(children: .combine)
  }
}

/// Schedule and filing terms use the same voice. A symbol conveys the field
/// even when color is unavailable, and a long recurrence can wrap in full.
private struct MobileCaptureFacts: View {
  let words: [LorvexCapturePreview.Word]

  var body: some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: LorvexDesign.Spacing.s, fillsWidth: true) {
      ForEach(words) { word in
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
          if let symbol = symbol(for: word.id) {
            Image(systemName: symbol)
              .font(.footnote)
              .foregroundStyle(word.role == .plan ? Color.accentColor : .secondary)
              .accessibilityHidden(true)
          }
          Text(userContent: word.label)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .foregroundStyle(Color.primary.opacity(0.76))
  }

  private func symbol(for key: String) -> String? {
    switch key {
    case "when": "calendar"
    case "time": "clock"
    case "length": "timer"
    case "repeats": "repeat"
    case "due": "flag"
    case "list": "list.bullet"
    case "priority": "exclamationmark.circle"
    default: nil
    }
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
