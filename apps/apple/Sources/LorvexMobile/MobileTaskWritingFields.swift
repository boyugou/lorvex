import LorvexCore
import SwiftUI

/// The words of a task that its detail edits in place.
enum MobileTaskWriting: Hashable {
  case title, notes
}

/// The task's title as the page's headline, which a tap edits. Return or
/// leaving the field saves it.
struct MobileTaskTitleField: View {
  let task: LorvexTask
  let focus: FocusState<MobileTaskWriting?>.Binding
  let save: (String) async -> Bool
  @State private var draft: MobileInlineText

  init(task: LorvexTask, focus: FocusState<MobileTaskWriting?>.Binding, save: @escaping (String) async -> Bool) {
    self.task = task
    self.focus = focus
    self.save = save
    _draft = State(initialValue: MobileInlineText(task.title))
  }

  var body: some View {
    let name = String(
      localized: "task_edit.title_placeholder", defaultValue: "Title", table: "Localizable",
      bundle: MobileL10n.bundle)
    TextField(name, text: $draft.text, axis: .vertical)
      .font(LorvexDesign.Typography.detailTitle)
      .foregroundStyle(task.status.isResolved ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      .submitLabel(.done)
      .focused(focus, equals: .title)
      .onSubmit { focus.wrappedValue = nil }
      .onChange(of: draft.text) { old, new in
        let paragraph = MobileInlineText.paragraph(from: old, to: new)
        if paragraph.text != new { draft.text = paragraph.text }
        if paragraph.returned { focus.wrappedValue = nil }
      }
      .onChange(of: task.title) { _, title in draft.follow(title) }
      .onChange(of: focus.wrappedValue) { old, _ in
        if old == .title { finish() }
      }
      .onDisappear(perform: finish)
      .mobileDetailHeadline()
      .accessibilityLabel(name)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("task.detail.title")
  }

  private func finish() {
    guard let title = draft.finish(allowsEmpty: false) else { return }
    Task {
      if await !save(title.trimmingCharacters(in: .whitespacesAndNewlines)) { draft.saveFailed() }
    }
  }
}

/// The task's notes, which read as text with working links until a tap turns
/// them into an editor. Leaving the editor saves them, and it stays open until
/// the task holds the words, so a save that fails loses none. Emptied notes
/// take the section away again.
struct MobileTaskNotesSection: View {
  let notes: String
  @Binding var isWriting: Bool
  let focus: FocusState<MobileTaskWriting?>.Binding
  let save: (String) async -> Bool
  @State private var draft: MobileInlineText

  init(
    notes: String, isWriting: Binding<Bool>, focus: FocusState<MobileTaskWriting?>.Binding,
    save: @escaping (String) async -> Bool
  ) {
    self.notes = notes
    _isWriting = isWriting
    self.focus = focus
    self.save = save
    _draft = State(initialValue: MobileInlineText(notes))
  }

  static var title: String {
    String(
      localized: "task_detail.notes.title", defaultValue: "Notes", table: "Localizable", bundle: MobileL10n.bundle)
  }

  var body: some View {
    Section {
      if isWriting {
        MobilePlainTextEditor(text: $draft.text, placeholder: Self.title, minHeight: 120)
          .focused(focus, equals: .notes)
          .onAppear { focus.wrappedValue = .notes }
          .accessibilityIdentifier("task.detail.notes.editor")
      } else {
        Text(userContent: LorvexLinkedText.webAttributed(draft.text))
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(Color.primary.opacity(0.8))
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { isWriting = true }
          .accessibilityAction(named: Text(editLabel)) { isWriting = true }
          .accessibilityIdentifier("task.detail.notes")
      }
    } header: {
      Text(Self.title).foregroundStyle(Color.primary.opacity(0.72))
    }
    .onChange(of: notes) { _, notes in draft.follow(notes) }
    .onChange(of: focus.wrappedValue) { old, _ in
      if old == .notes { finish() }
    }
    .onChange(of: draft.hasEdit || focus.wrappedValue == .notes) { _, needsEditor in
      if !needsEditor { isWriting = false }
    }
    .onDisappear(perform: finish)
  }

  private var editLabel: String {
    String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private func finish() {
    guard let notes = draft.finish(allowsEmpty: true) else { return }
    Task {
      if await !save(notes) { draft.saveFailed() }
    }
  }
}
