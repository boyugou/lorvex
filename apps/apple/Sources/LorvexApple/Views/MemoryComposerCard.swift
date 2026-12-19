import LorvexCore
import SwiftUI

/// The add / edit composer for memory entries, pinned above the entry list.
///
/// A key + content draft shared by the create and edit flows. Memory is the
/// assistant's context about the user, so the app writes it as the AI actor,
/// through the same `LorvexMemoryServicing` upsert as every other memory write.
struct MemoryComposerCard: View {
  @Bindable var store: AppStore
  @FocusState private var keyFocused: Bool
  var cancelCreate: (() -> Void)?
  /// Dismiss only the composer whose contents were saved and cleared.
  var onSaved: (() -> Void)? = nil

  /// Old field editors can deliver a final write after the user switches
  /// notes. Reject it for both the key and the body.
  private func draftBinding(_ field: ReferenceWritableKeyPath<AppStore, String>, generation: Int) -> Binding<String> {
    Binding(
      get: { store[keyPath: field] },
      set: { newValue in
        guard store.memoryDraftGeneration == generation else { return }
        store[keyPath: field] = newValue
      })
  }

  var body: some View {
    MemoryCard {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        if let editingKey = store.memoryEditingKey {
          editingBanner(editingKey)
        } else {
          Label(
            String(
              localized: "memory.composer.title", defaultValue: "New Memory", table: "Localizable",
              bundle: LorvexL10n.bundle),
            systemImage: "square.and.pencil"
          )
          .font(LorvexDesign.Typography.sectionHeader)
          .accessibilityIdentifier("memory.composer.title")
        }

        let keyLabel = String(
          localized: "memory.field.key", defaultValue: "Title", table: "Localizable", bundle: LorvexL10n.bundle)
        fieldLabel(keyLabel)
        TextField(
          String(
            localized: "memory.field.key.example", defaultValue: "e.g. coffee order",
            table: "Localizable",
            bundle: LorvexL10n.bundle),
          text: draftBinding(\.memoryKeyDraft, generation: store.memoryDraftGeneration)
        )
        .textFieldStyle(.plain)
        .font(LorvexDesign.Typography.primaryEmphasis)
        .lorvexInsetPanel(padding: LorvexDesign.Spacing.s)
        .id(store.memoryDraftGeneration)
        .focused($keyFocused)
        .task(id: store.memoryDraftGeneration) {
          if store.memoryEditingKey == nil && store.memoryKeyDraft.isEmpty && store.memoryContentDraft.isEmpty {
            keyFocused = true
          }
        }
        .accessibilityLabel(keyLabel)
        .accessibilityIdentifier("memory.field.key")

        let contentLabel = String(
          localized: "memory.composer.content_label", defaultValue: "Content",
          table: "Localizable",
          bundle: LorvexL10n.bundle)
        fieldLabel(contentLabel)
        LorvexPlainTextEditor(
          text: draftBinding(\.memoryContentDraft, generation: store.memoryDraftGeneration),
          documentID: store.memoryDraftGeneration,
          placeholder: String(
            localized: "memory.field.content",
            defaultValue: "What should the assistant remember?",
            table: "Localizable",
            bundle: LorvexL10n.bundle),
          minHeight: 48,
          maxHeight: 96,
          fontSize: 14,
          growsWithContent: true
        )
        .lorvexInsetPanel(padding: LorvexDesign.Spacing.xs)
        .accessibilityLabel(contentLabel)
        .accessibilityIdentifier("memory.field.content")

        HStack(spacing: LorvexDesign.Spacing.m) {
          // A visible reason for the disabled Save: both fields are required, and
          // placeholders alone left it unclear which one was still missing.
          if showsSaveRequirementHint {
            Label(
              store.memoryKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? String(
                  localized: "memory.field.key.example", defaultValue: "e.g. coffee order",
                  table: "Localizable", bundle: LorvexL10n.bundle)
                : String(
                  localized: "memory.field.content", defaultValue: "What should the assistant remember?",
                  table: "Localizable", bundle: LorvexL10n.bundle),
              systemImage: "info.circle"
            )
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)
            .accessibilityIdentifier("memory.save.requirement")
          }
          Spacer(minLength: 0)
          if store.memoryEditingKey != nil {
            Button(
              String(
                localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle)
            ) {
              store.cancelEditingMemory()
            }
            .accessibilityIdentifier("memory.edit.cancel")
          } else if let cancelCreate {
            Button(
              String(
                localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle)
            ) {
              cancelCreate()
            }
            .accessibilityIdentifier("memory.create.cancel")
          }
          Button {
            Task {
              await store.saveMemoryDraft(onDraftCleared: onSaved)
            }
          } label: {
            Text(
              store.memoryEditingKey == nil
                ? String(
                  localized: "common.create", defaultValue: "Create", table: "Localizable", bundle: LorvexL10n.bundle)
                : String(
                  localized: "memory.composer.update", defaultValue: "Update", table: "Localizable",
                  bundle: LorvexL10n.bundle))
          }
          .buttonStyle(LorvexWorkButtonStyle())
          .disabled(!store.canSaveMemoryDraft)
          .accessibilityIdentifier("memory.save")
        }
        .buttonStyle(.borderless)
        .padding(.top, LorvexDesign.Spacing.xs)
      }
    }
  }

  private func fieldLabel(_ text: String) -> some View {
    Text(text)
      .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
      .foregroundStyle(.secondary)
  }

  /// Keep the original name in view even as the key changes.
  private func editingBanner(_ key: String) -> some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "pencil")
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(
        String(
          format: String(
            localized: "memory.editing_banner",
            defaultValue: "Editing \u{201C}%@\u{201D}",
            table: "Localizable",
            bundle: LorvexL10n.bundle
          ),
          MemoryEntry.displayTitle(forKey: key)
        )
      )
      .font(LorvexDesign.Typography.sectionHeader)
      .lineLimit(1)
    }
    .accessibilityIdentifier("memory.edit.banner")
  }

  /// True once the user has started a draft (one field filled) but it isn't yet
  /// saveable — so the disabled Save button shows a reason rather than appearing
  /// broken.
  private var showsSaveRequirementHint: Bool {
    guard !store.isSavingMemory else { return false }
    let key = store.memoryKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    let content = store.memoryContentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    return key.isEmpty != content.isEmpty
  }
}

/// An elevated surface for the memory composer. Routes through the shared
/// `.lorvexCard()` chrome so the composer matches every other card in the app
/// (`Palette.card` surface, `Radius.card` corners, the card shadow). The entry
/// list itself has no cards.
struct MemoryCard<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    content.lorvexCard()
  }
}
