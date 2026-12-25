import LorvexCore
import SwiftUI

/// Which fields of an edit a person leaves as they are. It holds when the edit is read again.
struct AssistantEditChoice {
  private var omitted: Set<String> = []
  private var hasChosen = false

  func includes(_ field: String) -> Bool { !omitted.contains(field) }

  mutating func set(_ field: String, included: Bool) {
    hasChosen = true
    if included { omitted.remove(field) } else { omitted.insert(field) }
  }

  func selection(of edit: AssistantEdit) -> Set<String> { edit.restorable.subtracting(omitted) }

  /// Also for the last field that can be put back, once it may be one the person left out.
  func isOffered(for edit: AssistantEdit) -> Bool {
    edit.allowsSelection || hasChosen && edit.canUndo && !edit.isDeferral
  }
}

/// Compare the recorded change before acting. Once committed, show the
/// actual saved values so the historic arrow cannot imply another edit.
struct AssistantEditComparison: View {
  let edit: AssistantEdit
  let result: UndoAIChangeResult?
  let timeZone: TimeZone
  let undo: (Set<String>) -> Void
  @State private var choice = AssistantEditChoice()

  private var selection: Set<String> { choice.selection(of: edit) }
  private var offersChoice: Bool { choice.isOffered(for: edit) }
  private var fields: AssistantEditFields { AssistantEditFields(edit: edit, timeZone: timeZone) }

  private var undoTitle: String {
    String(
      localized: "habit_detail.history.undo", defaultValue: "Undo", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if offersChoice && result == nil {
        Text(
          String(
            localized: "assistant.task_edits.choose", defaultValue: "Choose what to undo",
            table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.primaryEmphasis)
      }
      if result == nil {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Text(AssistantEditCopy.before).frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "arrow.forward").hidden()
          Text(
            String(
              localized: "settings.tab.mcp_host", defaultValue: "Assistant", table: "Localizable",
              bundle: LorvexL10n.bundle)
          )
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
      }
      ForEach(edit.fields, id: \.self) { field in
        if let result {
          outcome(
            field, saved: result.subject, restored: edit.undone.contains(field) || result.reverted.contains(field))
        } else {
          comparison(field)
        }
      }
      if result == nil && edit.canUndo {
        HStack {
          Spacer()
          Button {
            undo(selection)
          } label: {
            Label {
              if offersChoice {
                Text(verbatim: "\(undoTitle) (\(selection.count.formatted()))")
                  .monospacedDigit()
              } else {
                Text(undoTitle)
              }
            } icon: {
              Image(systemName: "arrow.uturn.backward")
            }
          }
          .disabled(selection.isEmpty)
          .accessibilityIdentifier("assistant.edit.undo")
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(LorvexDesign.Spacing.m)
    .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
  }

  private func outcome(_ field: String, saved: UndoAIChangeResult.Subject, restored: Bool) -> some View {
    let locked = edit.protected.contains(field) || edit.isDeferral
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      HStack(alignment: .firstTextBaseline) {
        Text(label(field)).fontWeight(.medium)
        Spacer()
        if restored {
          Label(AssistantEditCopy.undone, systemImage: "checkmark.circle")
            .foregroundStyle(LorvexDesign.Palette.accent)
        } else {
          Label(AssistantEditCopy.keep, systemImage: locked ? "lock.fill" : "equal")
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.secondary)
      value(field, saved).font(LorvexDesign.Typography.primaryText)
    }
    .accessibilityElement(children: .combine)
  }

  private func comparison(_ field: String) -> some View {
    let locked = edit.protected.contains(field)
    let before = fields.text(field, of: edit.before)
    let after = fields.text(field, of: edit.after)
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      if offersChoice && !locked {
        Toggle(
          isOn: Binding(
            get: { choice.includes(field) }, set: { choice.set(field, included: $0) }
          )
        ) {
          Text(label(field)).font(LorvexDesign.Typography.primaryEmphasis)
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(Text("\(undoTitle) \(label(field))"))
        .accessibilityIdentifier("assistant.edit.field." + field)
      } else {
        Text(label(field)).font(LorvexDesign.Typography.secondaryText)
          .fontWeight(.medium).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          value(field, edit.before, text: before, comparedWith: after)
          Image(systemName: "arrow.forward").foregroundStyle(.tertiary).accessibilityHidden(true)
          value(field, edit.after, text: after, comparedWith: before)
        }
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(locked || !choice.includes(field) ? .secondary : .primary)
        if edit.undone.contains(field) {
          Label(AssistantEditCopy.undone, systemImage: "checkmark.circle")
            .foregroundStyle(LorvexDesign.Palette.accent)
            .font(LorvexDesign.Typography.secondaryText)
        } else if locked {
          HStack(alignment: .firstTextBaseline) {
            Label(AssistantEditCopy.keep, systemImage: "lock.fill")
              .foregroundStyle(.secondary)
            value(field, edit.current)
          }
          .font(LorvexDesign.Typography.secondaryText)
          .fontWeight(.medium)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  private func label(_ field: String) -> String { AssistantEditFields.label(field) }

  private func textValue(_ field: String, _ text: String, comparedWith other: String?) -> Text {
    guard let other, ["content", "notes", "description"].contains(field),
      let change = AssistantEditExcerpt.change(in: text, comparedWith: other)
    else { return Text(userContent: text.isEmpty ? "—" : text) }
    var marked = AttributedString(text)
    if let range = Range<AttributedString.Index>(change, in: marked) {
      marked[range].inlinePresentationIntent = .stronglyEmphasized
      marked[range].backgroundColor = LorvexDesign.Palette.selectionFill
    }
    return Text(userContent: marked)
  }

  private func value(
    _ field: String, _ item: UndoAIChangeResult.Subject, text: String? = nil, comparedWith other: String? = nil
  ) -> some View {
    let content = text ?? fields.text(field, of: item)
    return HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
      if field == "color" {
        Image(systemName: "circle.fill")
          .imageScale(.small)
          .foregroundStyle(LorvexDesign.Palette.eventTint(item.color))
          .accessibilityHidden(true)
      }
      if let icon = AssistantEditFields.icon(field, of: item) {
        Image(systemName: icon).imageScale(.small).foregroundStyle(.secondary).accessibilityHidden(true)
      }
      textValue(field, content, comparedWith: other)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
  }
}
