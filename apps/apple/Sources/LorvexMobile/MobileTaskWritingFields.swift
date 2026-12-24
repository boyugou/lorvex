import LorvexCore
import SwiftUI

/// The task's title as the page's headline, which a tap edits. Return or
/// leaving the field saves it.
struct MobileTaskTitleField: View {
  let task: LorvexTask
  let focus: FocusState<Bool>.Binding
  let save: (String) async -> Bool
  let writing: MobileOpenWriting
  @State private var draft: MobileInlineText
  @State private var id = UUID()
  @State private var saving: Task<Bool, Never>?

  init(
    task: LorvexTask, focus: FocusState<Bool>.Binding, writing: MobileOpenWriting,
    save: @escaping (String) async -> Bool
  ) {
    self.task = task
    self.focus = focus
    self.writing = writing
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
      .focused(focus)
      .onSubmit { focus.wrappedValue = false }
      .onChange(of: draft.text) { old, new in
        let paragraph = MobileInlineText.paragraph(from: old, to: new)
        if paragraph.text != new { draft.text = paragraph.text }
        if paragraph.returned { focus.wrappedValue = false }
      }
      .onChange(of: task.title) { _, title in draft.follow(title) }
      .onChange(of: focus.wrappedValue) { old, _ in
        if old { store(draft.finish(allowsEmpty: false)) }
      }
      .onAppear {
        writing.open(id, of: task.id, hasEdit: { draft.hasEdit }) {
          guard draft.hasEdit else { return true }
          let submitted = draft.text
          store(draft.pause(allowsEmpty: false))
          let saved = await saving?.value ?? true
          return saved && (draft.text == submitted || !draft.hasEdit)
        }
      }
      .onDisappear {
        store(draft.finish(allowsEmpty: false))
        writing.close(id)
      }
      .mobileDetailHeadline()
      .accessibilityLabel(name)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("task.detail.title")
  }

  private func store(_ title: String?) {
    guard let title else { return }
    saving = Task {
      let saved = await save(title.trimmingCharacters(in: .whitespacesAndNewlines))
      if !saved { draft.saveFailed() }
      return saved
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
  let focus: Binding<Bool>
  let save: (String) async -> Bool
  let taskID: LorvexTask.ID
  @State private var insertionPoint: CGPoint?
  let writing: MobileOpenWriting
  @State private var draft: MobileInlineText
  @State private var id = UUID()
  @State private var saving: Task<Bool, Never>?

  init(
    notes: String, of taskID: LorvexTask.ID, isWriting: Binding<Bool>, focus: Binding<Bool>,
    writing: MobileOpenWriting, save: @escaping (String) async -> Bool
  ) {
    self.notes = notes
    self.taskID = taskID
    self.writing = writing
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
        MobilePlainTextEditor(
          text: $draft.text, accessibilityLabel: Self.title, minHeight: 120, editing: focus,
          externalRevision: draft.externalRevision, initialTap: insertionPoint
        )
        .onAppear { focus.wrappedValue = true }
        .accessibilityIdentifier("task.detail.notes.editor")
      } else {
        Text(userContent: LorvexLinkedText.webAttributed(draft.text))
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(Color.primary.opacity(0.8))
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { point in
            insertionPoint = point
            isWriting = true
          }
          .accessibilityAction(named: Text(editLabel)) {
            insertionPoint = nil
            isWriting = true
          }
          .accessibilityIdentifier("task.detail.notes")
      }
    } header: {
      Text(Self.title).foregroundStyle(Color.primary.opacity(0.72))
    }
    .onChange(of: isWriting) { _, active in
      if !active { insertionPoint = nil }
    }
    .onChange(of: notes) { _, notes in draft.follow(notes) }
    .onChange(of: focus.wrappedValue) { old, _ in
      if old { store(draft.finish(allowsEmpty: true)) }
    }
    .onChange(of: draft.hasEdit || focus.wrappedValue) { _, needsEditor in
      if !needsEditor { isWriting = false }
    }
    .onAppear {
      writing.open(id, of: taskID, hasEdit: { draft.hasEdit }) {
        guard draft.hasEdit else { return true }
        let submitted = draft.text
        store(draft.pause(allowsEmpty: true))
        let saved = await saving?.value ?? true
        return saved && (draft.text == submitted || !draft.hasEdit)
      }
    }
    .onDisappear {
      store(draft.finish(allowsEmpty: true))
      writing.close(id)
    }
  }

  private var editLabel: String {
    String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private func store(_ notes: String?) {
    guard let notes else { return }
    saving = Task {
      let saved = await save(notes)
      if !saved { draft.saveFailed() }
      return saved
    }
  }
}
