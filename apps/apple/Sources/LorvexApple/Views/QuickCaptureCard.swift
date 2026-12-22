import LorvexCore
import SwiftUI

/// The Quick Capture window's content: one field, the details it reads out of
/// the line (the same words the menu bar's field and the quick-add rows show),
/// and, once the task is written, where it landed.
///
/// The card uses an opaque writing surface over other apps. The clear window
/// carries the margin its shadow needs. `onSizeChange` reports the size the
/// content wants (card and margin) so the window can fit it as the preview line
/// comes and goes.
struct QuickCaptureCard: View {
  @Bindable var model: QuickCaptureModel
  var onSizeChange: (CGSize) -> Void = { _ in }

  @FocusState private var fieldFocused: Bool
  @State private var editingDay = false
  @State private var selection: TextSelection?

  var body: some View {
    let reading = model.store.captureReading(model.text, corrections: model.corrections)
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      field
      if case .failed(let message) = model.phase, !message.isEmpty {
        failure(message)
      } else if reading.hasDetails || model.keepsOriginalTitle {
        QuickAddCaptureOptions(
          reading: reading, corrections: $model.corrections, keepsOriginalTitle: $model.keepsOriginalTitle,
          previewLimit: QuickAddRowMetrics.previewLimit, embeddedDay: $editingDay
        )
        .padding(.leading, QuickCaptureMetrics.detailsLeading)
      }
      if !model.unsent.isEmpty {
        CaptureDraftMenu(lines: model.unsent, resume: model.resume)
          .padding(.leading, QuickCaptureMetrics.detailsLeading)
          .accessibilityIdentifier("quickCapture.unsent")
      }
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(width: QuickCaptureMetrics.cardWidth, alignment: .leading)
    .background {
      let shape = RoundedRectangle(cornerRadius: QuickCaptureMetrics.cornerRadius, style: .continuous)
      shape.fill(LorvexDesign.Palette.card)
        .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        .overlay { shape.strokeBorder(LorvexDesign.Palette.separator, lineWidth: 1) }
    }
    .padding(QuickCaptureMetrics.shadowMargin)
    .onGeometryChange(for: CGSize.self, of: { $0.size }, action: onSizeChange)
    .onChange(of: model.text) {
      editingDay = false
      model.corrections.retainMatches(in: reading.original)
    }
    .onChange(of: model.focusRequest) { focusField() }
    .onChange(of: fieldFocused) { _, focused in
      if focused { placeCaretAtEnd() }
    }
    .task { focusField() }
    .onExitCommand {
      if editingDay { editingDay = false } else { model.cancel() }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(QuickCaptureCopy.windowTitle)
  }

  private func focusField() {
    fieldFocused = true
    placeCaretAtEnd()
  }

  /// Puts the caret after the last character. A line kept from a dismissed
  /// presentation is continued, not selected, so the next keystroke does not
  /// replace it. AppKit selects a field's whole text as it takes focus, so the
  /// caret is placed again once the focus has landed.
  private func placeCaretAtEnd() {
    selection = TextSelection(insertionPoint: model.text.endIndex)
  }

  /// Keeps the selection inside `text` when the line shrinks under it: Escape
  /// empties it and a pasted line loses its line break, while the selection
  /// still points past the new end.
  private func clampSelection(to text: String) {
    guard case .selection(let range)? = selection?.indices, range.upperBound > text.endIndex
    else { return }
    selection = TextSelection(insertionPoint: text.endIndex)
  }

  /// Make the receipt the empty field's prompt. Removing the field for
  /// the confirmation would drop the first keystrokes of the next task.
  private var confirmation: String? {
    guard case .captured(let name) = model.phase else { return nil }
    return AppStore.captureToastMessage(count: 1, listName: name)
  }

  private func submit() {
    if model.submit() != nil { fieldFocused = true }
  }

  private var field: some View {
    let message = confirmation
    return HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: message == nil ? "plus.circle.fill" : "checkmark.circle.fill")
        .font(LorvexDesign.Typography.sectionHeader)
        .foregroundStyle(message == nil ? LorvexDesign.Palette.accent : LorvexDesign.Palette.done)
        .frame(width: QuickCaptureMetrics.iconWidth)
        .accessibilityHidden(true)
      TextField(
        QuickCaptureCopy.placeholder, text: $model.text, selection: $selection,
        prompt: Text(verbatim: message ?? QuickCaptureCopy.placeholder)
          .foregroundColor(message == nil ? .secondary : .primary)
      )
      .textFieldStyle(.plain)
      .font(LorvexDesign.Typography.primaryText)
      .focused($fieldFocused)
      .onSubmit(submit)
      .lorvexSingleLine($model.text)
      .onChange(of: model.text) { _, text in clampSelection(to: text) }
      .onChange(of: message, initial: true) { _, message in
        if let message { AccessibilityNotification.Announcement(message).post() }
      }
      .accessibilityIdentifier("quickCapture.field")
      if model.showsProgress {
        ProgressView()
          .controlSize(.small)
          .accessibilityLabel(QuickCaptureCopy.windowTitle)
      } else if model.text.trimmedNilIfEmpty != nil {
        CaptureSubmitButton(action: submit)
          .accessibilityIdentifier("quickCapture.submit")
      }
    }
    .frame(minHeight: 30)
  }

  private func failure(_ message: String) -> some View {
    Text(message)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
      .padding(.leading, QuickCaptureMetrics.detailsLeading)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("quickCapture.failure")
  }
}

/// The window's measurements.
enum QuickCaptureMetrics {
  /// The writing surface's width.
  static let cardWidth: CGFloat = 520
  static let cornerRadius: CGFloat = LorvexDesign.Radius.m * 2
  /// Transparent room around the card for the card's shadow.
  static let shadowMargin: CGFloat = LorvexDesign.Spacing.l
  /// The leading symbol's column.
  static let iconWidth: CGFloat = 20
  /// Lines the details up with the field's text, past the leading symbol.
  static let detailsLeading = iconWidth + LorvexDesign.Spacing.s
  /// How far down the screen's usable area the window's top edge hangs.
  static let topInsetFraction: CGFloat = 0.2
}

/// The window's own strings; the field's prompt is the menu bar field's.
enum QuickCaptureCopy {
  /// The window's name, for VoiceOver and the window list: the command's.
  static var windowTitle: String { AppCommand.quickCapture.title }

  static var placeholder: String {
    String(
      localized: "menubar.quick_add", defaultValue: "Add a task, then press Return",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
