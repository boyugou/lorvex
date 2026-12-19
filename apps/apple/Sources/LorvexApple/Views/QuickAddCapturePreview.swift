import LorvexCore
import SwiftUI

extension AppStore {
  /// The preview `QuickAddRow` shows next to its field while the user types.
  /// Empty when the line carries no details, so a plain title shows nothing.
  func quickAddPreview(_ text: String) -> LorvexCapturePreview {
    LorvexCapturePreview(parse: captureParse(text), logicalDay: logicalTodayDateString)
  }
}

/// The preview beside the quick-add field: "Adds “Call the caterer”" followed by the
/// recognized details as tinted words, so the user sees what Return will create
/// before pressing it. `showsTitle` is false where the title is already on
/// screen, as in a command-palette row, leaving the words alone.
struct QuickAddPreviewLine: View {
  let preview: LorvexCapturePreview
  var showsTitle = true

  var body: some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xxs, fillsWidth: true) {
      if showsTitle {
        Text(preview.addsLine)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      ForEach(preview.words) { word in
        LorvexCapturePreviewWordView(
          word: word, horizontalPadding: 5, verticalPadding: 1, washOpacity: 0.1)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("workspace.quickAdd.preview")
  }
}

/// The parsed details disappear as soon as the user chooses the original title.
struct QuickAddCaptureOptions: View {
  let reading: QuickAddReading
  @Binding var corrections: LorvexCaptureCorrections
  @Binding var keepsOriginalTitle: Bool
  var previewLimit: CGFloat? = nil
  var embeddedDay: Binding<Bool>? = nil
  @State private var popoverDay = false
  private var editingDay: Binding<Bool> { embeddedDay ?? $popoverDay }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      if !keepsOriginalTitle {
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
      LorvexCaptureTitleToggle(keepsOriginalTitle: $keepsOriginalTitle)
      if let embeddedDay, embeddedDay.wrappedValue {
        Divider()
        QuickAddDayPicker(reading: reading, corrections: $corrections, editingDay: editingDay, inline: true)
      }
    }
    .onChange(of: reading.original) { editingDay.wrappedValue = false }
    .onChange(of: keepsOriginalTitle) { editingDay.wrappedValue = false }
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
