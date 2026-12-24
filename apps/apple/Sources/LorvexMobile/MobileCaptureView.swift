import LorvexCore
import SwiftUI

struct MobileCaptureSections<Destinations: View>: View {
  @Binding var draft: MobileCaptureDraft
  let isCapturing: Bool
  let preview: LorvexCapturePreview
  let plan: MobileCapturePlan
  let previewLine: (String) -> LorvexCapturePreview
  @ViewBuilder let destinations: () -> Destinations
  let onSubmit: (() async -> Void)?
  @FocusState private var focusedField: Field?

  private enum Field {
    case title
    case notes
  }

  var body: some View {
    let lines = plan.titles
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        titleField
          .frame(minHeight: 44, alignment: .topLeading)
        if plan.offersChoice {
          MobileCaptureLineChoice(asOneTask: $draft.asOneTask)
        }
        destinations()
        if !preview.title.isEmpty || lines.count > 1 || draft.keepsOriginalTitle {
          MobileCaptureSummary(
            lines: lines, preview: preview, previewLine: previewLine,
            keepsOriginalTitle: $draft.keepsOriginalTitle
          )
          .padding(.top, LorvexDesign.Spacing.xs)
        }
        Divider().padding(.top, LorvexDesign.Spacing.xs)
        if let body = plan.body {
          Label {
            Text(userContent: body)
              .lineLimit(2)
          } icon: {
            Image(systemName: "note.text")
          }
          .font(.subheadline)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .accessibilityLabel(notesTitle)
          .accessibilityValue(Text(userContent: body))
          .accessibilityIdentifier("mobileCapture.body")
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

  private var notesTitle: String {
    String(
      localized: "capture.notes_placeholder", defaultValue: "Notes", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  private var notesScope: String? {
    guard plan.offersChoice else { return nil }
    if plan.body != nil {
      return String(
        localized: "capture.lines.more", defaultValue: "Additional notes", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
    return String(
      localized: "capture.lines.shared", defaultValue: "Notes for all tasks", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  @ViewBuilder private var notesField: some View {
    if let notesScope, !draft.notes.isEmpty {
      Text(notesScope)
        .font(.footnote.weight(.medium))
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .accessibilityHidden(true)
    }
    MobilePlainTextEditor(
      text: $draft.notes,
      placeholder: notesScope ?? notesTitle,
      accessibilityLabel: notesScope
        ?? String(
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

private struct MobileCaptureLineChoice: View {
  @Binding var asOneTask: Bool

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: LorvexDesign.Spacing.xs) { options }
      VStack(spacing: LorvexDesign.Spacing.xs) { options }
    }
    .padding(LorvexDesign.Spacing.xxs)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: LorvexDesign.Spacing.m))
  }

  @ViewBuilder private var options: some View {
    option(
      false,
      title: String(
        localized: "capture.lines.separate", defaultValue: "One per line", table: "Localizable",
        bundle: MobileL10n.bundle))
    option(
      true,
      title: String(
        localized: "capture.lines.single", defaultValue: "Task + notes", table: "Localizable",
        bundle: MobileL10n.bundle))
  }

  private func option(_ single: Bool, title: String) -> some View {
    let selected = single == asOneTask
    return Button {
      asOneTask = single
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: single ? "note.text" : "checklist")
          .foregroundStyle(selected ? LorvexDesign.Palette.accent : .secondary)
        Text(title)
          .fixedSize(horizontal: false, vertical: true)
      }
      .font(.subheadline.weight(.medium))
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(
        selected ? LorvexDesign.Palette.card : .clear,
        in: RoundedRectangle(cornerRadius: LorvexDesign.Spacing.m - LorvexDesign.Spacing.xxs)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier(single ? "mobileCapture.mode.note" : "mobileCapture.mode.tasks")
  }
}
