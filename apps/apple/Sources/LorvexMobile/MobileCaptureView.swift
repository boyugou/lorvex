import LorvexCore
import SwiftUI

struct MobileCaptureSections<Destinations: View>: View {
  @Binding var draft: MobileCaptureDraft
  let isCapturing: Bool
  let preview: LorvexCapturePreview
  let lines: [String]
  let previewLine: (String) -> LorvexCapturePreview
  let showsDayPicker: Bool
  @ViewBuilder let destinations: () -> Destinations
  let onSubmit: (() async -> Void)?
  @FocusState private var focusedField: Field?

  private enum Field {
    case title
    case notes
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        titleField
          .frame(minHeight: 44, alignment: .topLeading)
        destinations()
        Divider().padding(.top, LorvexDesign.Spacing.xs)
        if !preview.title.isEmpty || lines.count > 1 || draft.keepsOriginalTitle {
          MobileCaptureSummary(
            lines: lines, preview: preview, showsDayPicker: showsDayPicker,
            previewLine: previewLine, keepsOriginalTitle: $draft.keepsOriginalTitle
          )
          .padding(.top, LorvexDesign.Spacing.xs)
          Divider()
        }
        notesField
      }
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .padding(.top, LorvexDesign.Spacing.m)
      .padding(.bottom, LorvexDesign.Spacing.s)
      .background(
        LorvexDesign.Palette.card,
        in: RoundedRectangle(cornerRadius: LorvexDesign.Spacing.l, style: .continuous)
      )
      if lines.isEmpty {
        // Surface the capture vocabulary: one task per line, details in words.
        Text(
          String(
            localized: "capture.footer.words",
            defaultValue:
              "One task per line. Words like “tomorrow”, “3pm”, “every Monday”, “20 min”, or “#list” fill in its details.",
            table: "Localizable", bundle: MobileL10n.bundle)
        )
        .padding(.horizontal, LorvexDesign.Spacing.m)
        .font(.footnote)
        .foregroundStyle(Color.primary.opacity(0.68))
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.top, LorvexDesign.Spacing.m)
    .padding(.bottom, LorvexDesign.Spacing.l)
    .disabled(isCapturing)
  }

  private var notesField: some View {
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
  }

  private var titlePlaceholder: String {
    String(
      localized: "capture.title_placeholder", defaultValue: "Title", table: "Localizable", bundle: MobileL10n.bundle)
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
