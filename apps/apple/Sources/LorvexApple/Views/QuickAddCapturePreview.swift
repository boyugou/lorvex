import LorvexCore
import SwiftUI

extension AppStore {
  /// The preview `QuickAddRow` shows next to its field while the user types.
  /// Empty when the line carries no details, so a plain title shows nothing.
  func quickAddPreview(_ text: String) -> LorvexCapturePreview {
    LorvexCapturePreview(parse: captureParse(text), logicalDay: logicalTodayDateString)
  }
}

/// The details recognized in a line whose title is already on screen, as in a
/// command-palette row: the chips alone, none of them editable.
struct QuickAddPreviewLine: View {
  let preview: LorvexCapturePreview

  var body: some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
      ForEach(preview.words) { CaptureChip($0) }
    }
  }
}

/// The recognized details, then how the title reads without them and the switch
/// that keeps it as typed. The chips and the switch both start at the leading
/// edge, so neither moves while the title grows. The parsed details disappear as
/// soon as the user chooses the original title.
struct QuickAddCaptureOptions: View {
  let reading: QuickAddReading
  @Binding var corrections: MacCaptureChoices
  @Binding var keepsOriginalTitle: Bool
  var previewLimit: CGFloat? = nil
  var embeddedDay: Binding<QuickAddDateField?>? = nil
  @State private var popoverDay: QuickAddDateField?
  private var editingDay: Binding<QuickAddDateField?> { embeddedDay ?? $popoverDay }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Group {
        let line = QuickAddEditableLine(
          reading: reading, corrections: $corrections, editingDay: editingDay,
          embedsCalendar: embeddedDay != nil)
        if let previewLimit {
          // Only the recognized words scroll. The field and the option
          // to keep the literal title stay visible even for a long paste.
          ViewThatFits(in: .vertical) {
            line.fixedSize(horizontal: false, vertical: true)
            LorvexScrollView { line }
          }
          .frame(maxHeight: previewLimit)
          .fixedSize(horizontal: false, vertical: true)
        } else {
          line
        }
      }
      if reading.hasDetails || keepsOriginalTitle {
        LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
          LorvexCaptureTitleToggle(keepsOriginalTitle: $keepsOriginalTitle)
            .frame(minHeight: CaptureChip.height)
          if !keepsOriginalTitle {
            Text(reading.preview.addsLine)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .truncationMode(.middle)
              .frame(minHeight: CaptureChip.height)
              .accessibilityIdentifier("workspace.quickAdd.title")
          }
        }
      }
      if let field = embeddedDay?.wrappedValue {
        Divider()
        QuickAddDayPicker(
          field: field, reading: reading, corrections: $corrections, editingDay: editingDay, inline: true
        )
        .id(field)
      }
    }
    .onChange(of: reading.original) { editingDay.wrappedValue = nil }
    .onChange(of: keepsOriginalTitle) { editingDay.wrappedValue = nil }
  }
}

/// The inline row and floating window offer the same pointer action
/// and keyboard cue. Return still belongs to the field for text composition.
struct CaptureSubmitButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(
        String(
          localized: "capture.add", defaultValue: "Add", table: "Localizable",
          bundle: LorvexL10n.bundle), systemImage: "return")
    }
    .buttonStyle(LorvexWorkButtonStyle())
    .fixedSize()
  }
}

struct CaptureDraftMenu: View {
  let lines: [InlineCaptureDraft.Line]
  let resume: (InlineCaptureDraft.Line) -> Void

  var body: some View {
    Menu {
      ForEach(lines) { line in
        Button {
          resume(line)
        } label: {
          Text(verbatim: line.text)
        }
      }
    } label: {
      Label(
        String(
          localized: "capture.unsent_drafts", defaultValue: "Unsent drafts",
          table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "tray")
    }
    .fixedSize()
  }
}
