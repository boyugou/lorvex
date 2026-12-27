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

  func captureLine(in plan: MobileCapturePlan, keepTitle: Bool) -> LorvexCaptureParse? {
    let lines = plan.titles
    guard !keepTitle, lines.count == 1 else { return nil }
    return lines.first.map(captureParse)
  }

  /// A list named in a sentence wins over the sheet. Without either, show
  /// and send the same workspace default, even when it isn't Inbox.
  func captureListID(for draft: MobileCaptureDraft, parsed: LorvexCaptureParse? = nil) -> LorvexList.ID {
    parsed?.listID ?? draft.defaultListID ?? lists?.defaultListID ?? LorvexListNaming.inboxID
  }

  /// A storage-frame day `offset` days after the logical today.
  func captureStorageDate(daysFromLogicalToday offset: Int) throws -> Date {
    guard let date = PlannedDayBridge.storageDate(forLogicalDay: logicalTodayString, addingDays: offset)
    else {
      throw LorvexCoreError.unsupportedOperation("Couldn't compute a date from the configured logical day.")
    }
    return date
  }

  /// The task a capture line creates. Recognized details become fields and
  /// leave the title; the typed line is kept as the raw input when it carried
  /// any. With no selected day or time, a plain line stays undated.
  func captureTaskDraft(line: String, notes: String, keepOriginalTitle: Bool = false) throws -> TaskCreateDraft {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    let parse = captureDraft.resolved(
      keepOriginalTitle ? LorvexCaptureParser.plainTitle(trimmed) : captureParse(trimmed),
      logicalDay: logicalTodayString)
    var draft = TaskCreateDraft(title: parse.title, notes: notes)
    draft.listID = captureListID(for: captureDraft, parsed: parse)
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
      parse: captureDraft.resolved(line, logicalDay: logicalTodayString), logicalDay: logicalTodayString)
  }

  /// The same choices as the write, including fallback values on plain lines.
  /// Read the displayed draft so a closing sheet keeps its destinations.
  func batchPreview(_ text: String, draft: MobileCaptureDraft) -> LorvexCapturePreview {
    let parse = draft.keepsOriginalTitle ? LorvexCaptureParser.plainTitle(text) : captureParse(text)
    let destination = captureListID(for: draft)
    let list = lists?.lists.first { $0.id == destination && !$0.isArchived }
    return LorvexCapturePreview(
      parse: draft.resolved(parse, logicalDay: logicalTodayString), logicalDay: logicalTodayString,
      defaultListName: list?.displayName ?? LorvexListNaming.localizedInboxName)
  }
}

/// Show the saved title independently of the switch that keeps the whole
/// sentence. Keep a batch folded until requested so moving the insertion
/// point doesn't parse the whole clipboard each time.
struct MobileCaptureSummary: View {
  let lines: [String]
  let preview: LorvexCapturePreview
  let previewLine: (String) -> LorvexCapturePreview
  @Binding var keepsOriginalTitle: Bool
  @State private var expanded = false

  private var isBatch: Bool { lines.count > 1 }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if isBatch {
        DisclosureGroup(isExpanded: $expanded) {
          LazyVStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
            ForEach(lines.indices, id: \.self) { index in
              batchRow(index)
            }
          }
          .padding(.vertical, LorvexDesign.Spacing.s)
        } label: {
          Label {
            Text(verbatim: "\(MobileDestination.tasks.title) (\(lines.count.formatted()))")
          } icon: {
            Image(systemName: "checklist")
          }
          .font(.subheadline.weight(.semibold))
          .frame(minHeight: 44)
          .contentShape(Rectangle())
        }
        .tint(.primary)
        .accessibilityIdentifier("mobileCapture.preview")
      }
      let showsTitle = !isBatch && !keepsOriginalTitle
      if showsTitle {
        Text(preview.addsLine)
          .font(.subheadline.weight(.medium))
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityHidden(true)
      }
      Toggle(isOn: $keepsOriginalTitle) {
        Text(LorvexCaptureTitleToggle.title)
          .font(.subheadline)
          .fixedSize(horizontal: false, vertical: true)
      }
      .toggleStyle(.switch)
      .frame(minHeight: 44)
      .accessibilityLabel(
        Text(
          verbatim: showsTitle
            ? "\(LorvexCaptureTitleToggle.title), \(preview.addsLine)"
            : LorvexCaptureTitleToggle.title)
      )
      .accessibilityIdentifier("capture.keepOriginalTitle")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onChange(of: isBatch) { expanded = false }
    .onChange(of: keepsOriginalTitle) { expanded = false }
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
struct MobileCaptureFacts: View {
  let words: [LorvexCapturePreview.Word]

  var body: some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: LorvexDesign.Spacing.s, fillsWidth: true) {
      ForEach(words) { word in
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
          if let symbol = word.systemImage {
            Image(systemName: symbol)
              .font(.footnote)
              .foregroundStyle(word.tint)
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
