import LorvexCore
import SwiftUI

/// Modal editor for an existing memory entry. Owns its OWN draft (seeded from the
/// entry) rather than the store's shared new-entry draft, so opening it never
/// clobbers text the user left half-typed in the New Memory sheet.
@MainActor
struct MobileStoreMemoryEditorSheet: View {
  @Bindable var store: MobileStore
  @State private var original: MemoryEntry?
  @State private var conflict: MemoryEditConflict?
  @Environment(\.dismiss) private var dismiss
  @State private var key: String
  @State private var content: String
  @FocusState private var focusedField: Field?

  private enum Field {
    case key
    case content
  }

  init(store: MobileStore, entry: MemoryEntry) {
    self.store = store
    _original = State(initialValue: entry)
    _key = State(initialValue: entry.key)
    _content = State(initialValue: entry.content)
  }

  private var canSave: Bool {
    !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !store.isSavingMemory && conflict == nil && hasChanges
  }

  var body: some View {
    NavigationStack {
      Form {
        if let conflict {
          Section {
            MemoryEditComparison(
              conflict,
              keep: String(
                localized: "suggestion.revision.carry", defaultValue: "Keep my edits",
                table: "Localizable", bundle: MobileL10n.bundle)
            ) { load in
              if load, let entry = conflict.current { content = entry.content }
              original = conflict.current
              self.conflict = nil
            }
          }
        }
        Section {
          TextField(
            String(
              localized: "memory.field.key", defaultValue: "Title", table: "Localizable",
              bundle: MobileL10n.bundle),
            text: $key
          )
          .font(.body.weight(.semibold))
          .autocorrectionDisabled()
          .focused($focusedField, equals: .key)
          .submitLabel(.next)
          .onSubmit { focusedField = .content }
          .accessibilityIdentifier("mobileMemory.editor.key")

          TextField(
            String(
              localized: "memory.field.content", defaultValue: "What should the assistant remember?",
              table: "Localizable",
              bundle: MobileL10n.bundle),
            text: $content,
            axis: .vertical
          )
          .lineLimit(4...12)
          .focused($focusedField, equals: .content)
          .submitLabel(.done)
          .onSubmit { save() }
          .accessibilityIdentifier("mobileMemory.editor.content")
        }
      }
      .disabled(store.isSavingMemory)
      .mobileSheetTitle(
        original == nil
          ? String(
            localized: "memory.new", defaultValue: "New Memory",
            table: "Localizable", bundle: MobileL10n.bundle)
          : String(
            localized: "memory.section.edit", defaultValue: "Edit Memory",
            table: "Localizable", bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(
              localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
              bundle: MobileL10n.bundle)
          ) {
            dismiss()
          }
          .accessibilityIdentifier("mobileMemory.editor.cancel")
        }

        ToolbarItem(placement: .confirmationAction) {
          Button {
            save()
          } label: {
            if store.isSavingMemory {
              ProgressView().tint(.white)
            } else {
              Text(
                String(
                  localized: "common.save", defaultValue: "Save", table: "Localizable",
                  bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!canSave)
          .accessibilityIdentifier("mobileMemory.editor.save")
        }
      }
    }
    .interactiveDismissDisabled(hasChanges || store.isSavingMemory)
    .mobileCompactEditorSheetPresentation()
  }

  private var hasChanges: Bool {
    original?.isEdited(key: key, content: content) ?? true
  }

  private func save() {
    guard canSave else { return }
    focusedField = nil
    Task {
      let saved = await store.saveMemoryEntryEdit(original: original, newKey: key, content: content) {
        conflict = $0
      }
      if saved {
        dismiss()
      }
    }
  }
}

extension MemoryEntry {
  /// Whether an editor of this entry that holds `key` and `content` has an
  /// edit that dismissing it would lose: either text differs from the entry's
  /// with whitespace at its ends ignored, as saving trims both.
  func isEdited(key: String, content: String) -> Bool {
    func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    return trimmed(key) != trimmed(self.key) || trimmed(content) != trimmed(self.content)
  }
}
