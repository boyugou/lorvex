import LorvexCore
import SwiftUI

struct MobileCaptureSections<Destinations: View>: View {
  @Binding var draft: MobileCaptureDraft
  let isCapturing: Bool
  /// Reads the details out of a single typed line for the preview under the
  /// title; several lines are previewed only by the footer hint.
  let preview: LorvexCapturePreview
  let isBatch: Bool
  let showsDayPicker: Bool
  @ViewBuilder let destinations: () -> Destinations
  let onSubmit: (() async -> Void)?
  @FocusState private var focusedField: Field?

  private enum Field {
    case title
    case notes
  }

  var body: some View {
    Section {
      titleField
      if !preview.words.isEmpty {
        MobileCapturePreviewLine(preview: preview, showsDay: !showsDayPicker)
          .transition(.opacity)
      }
      if !preview.words.isEmpty || draft.keepsOriginalTitle || isBatch {
        LorvexCaptureTitleToggle(keepsOriginalTitle: $draft.keepsOriginalTitle)
      }
      destinations()
      MobilePlainTextEditor(
        text: $draft.notes,
        placeholder: String(
          localized: "capture.notes_placeholder", defaultValue: "Notes", table: "Localizable",
          bundle: MobileL10n.bundle),
        accessibilityLabel: String(
          localized: "capture.notes.a11y", defaultValue: "Task notes", table: "Localizable",
          bundle: MobileL10n.bundle),
        minHeight: 44
      )
      .focused($focusedField, equals: .notes)
      .submitLabel(.done)
      .onSubmit { submit() }
      .accessibilityIdentifier("mobileCapture.notes")
    } footer: {
      if !draft.keepsOriginalTitle && preview.words.isEmpty {
        // Surface the capture vocabulary: one task per line, details in words.
        Text(
          String(
            localized: "capture.footer.words",
            defaultValue:
              "One task per line. Words like “tomorrow”, “3pm”, “every Monday”, “20 min”, or “#list” fill in its details.",
            table: "Localizable", bundle: MobileL10n.bundle))
          .foregroundStyle(Color.primary.opacity(0.72))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .disabled(isCapturing)
  }

  private var titlePlaceholder: String {
    String(localized: "capture.title_placeholder", defaultValue: "Title", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private var titleLabel: String {
    String(localized: "capture.title.a11y", defaultValue: "Task title", table: "Localizable", bundle: MobileL10n.bundle)
  }

  @ViewBuilder private var titleField: some View {
    #if os(iOS)
      if #available(iOS 27, *) {
        standardTitleField
      } else {
        MobileCaptureTitleEditor(text: $draft.title, accessibilityLabel: titleLabel)
          .overlay(alignment: .topLeading) {
            if draft.title.isEmpty {
              Text(titlePlaceholder)
                .font(.title3)
                .foregroundStyle(LorvexDesign.Palette.placeholderText)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
          }
      }
    #else
      standardTitleField
    #endif
  }

  private var standardTitleField: some View {
    TextField(titlePlaceholder, text: $draft.title, axis: .vertical)
      .font(.title3)
      .lineLimit(1...4)
      .focused($focusedField, equals: .title)
      .onAppear { focusedField = .title }
      .accessibilityLabel(titleLabel)
      .accessibilityIdentifier("mobileCapture.title")
  }

  private func submit() {
    Task {
      await onSubmit?()
    }
  }
}
