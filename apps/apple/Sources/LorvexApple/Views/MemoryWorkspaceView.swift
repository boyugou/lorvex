import LorvexCore
import SwiftUI

/// The macOS surface for AI memory: the key/content notes the assistant keeps
/// about the user's preferences and context. The entries render as rows in a
/// scroll view, like the other workspaces' catalogs, with hover and per-row
/// context menus; the composer above them appears on demand (New Memory, or a row's Edit) to add or edit an entry. The window's toolbar
/// search field (``WorkspaceView``) narrows the rows to the notes whose key or content match.
/// Memory is AI-managed context that the app edits as the AI actor.
struct MemoryWorkspaceView: View {
  @Bindable var store: AppStore
  @State private var isComposerPresented = false
  @State private var entryPendingDeletion: MemoryEntry?

  @State private var confirmsDiscard = false
  @State private var requestedEntryKey: String?

  var body: some View {
    VStack(spacing: 0) {
      header
      if showsComposer {
        composerRegion
      }
      // During a conflict, the second copy is already in the composer.
      // Reserve the available height for comparing it with the draft.
      if let conflict = store.memoryEditConflict {
        LorvexScrollView {
          MemoryReadingLane {
            MemoryEditComparison(
              conflict,
              keep: String(
                localized: "suggestion.revision.carry", defaultValue: "Keep my edits",
                table: "Localizable", bundle: LorvexL10n.bundle)
            ) { load in
              store.resolveMemoryConflict(conflict, loadSavedText: load)
            }
            .disabled(store.isSavingMemory)
            .padding(LorvexDesign.Spacing.l)
          }
          .padding(.horizontal, LorvexDesign.Spacing.l)
        }
      } else {
        entriesArea
      }
    }
    .background(LorvexDesign.Palette.card)
    .navigationTitle(
      String(localized: "sidebar.item.memory", defaultValue: "Memory", table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .toolbar {
      // Keep search on the trailing edge when the add action moves into the page.
      if #available(macOS 26, *), isEmptyWorkspace {
        ToolbarSpacer(.flexible)
      }
      if !isEmptyWorkspace {
        ToolbarItem(placement: .primaryAction) {
          Button(action: newMemory) { Label(newMemoryTitle, systemImage: "plus") }
            .help(newMemoryTitle)
            .accessibilityIdentifier("memory.toolbar.add")
        }
      }
    }
    .lorvexOpenDestinationActivity(selection: .memory, isActive: store.selection == .memory)
    .task {
      await store.loadMemory()
    }
    .alert(
      String(
        localized: "memory.composer.discard_title", defaultValue: "Discard unsaved changes?", table: "Localizable",
        bundle: LorvexL10n.bundle),
      isPresented: $confirmsDiscard
    ) {
      Button(
        String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle),
        role: .cancel
      ) {}
      Button(
        String(
          localized: "memory.composer.discard", defaultValue: "Discard", table: "Localizable", bundle: LorvexL10n.bundle
        ), role: .destructive
      ) {
        if let requestedEntryKey {
          // The row may have been changed or deleted by a peer while the alert was open.
          guard let entry = store.memoryEntries.first(where: { $0.key == requestedEntryKey }) else { return }
          openComposer(for: entry, discardingChanges: true)
        } else {
          openComposer(for: nil, discardingChanges: true)
        }
      }
    }
    .confirmationDialog(
      entryPendingDeletion.map(deleteMemoryDialogTitle) ?? "",
      isPresented: Binding(
        get: { entryPendingDeletion != nil },
        set: { if !$0 { entryPendingDeletion = nil } }
      ),
      titleVisibility: .visible,
      presenting: entryPendingDeletion
    ) { entry in
      Button(
        String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle),
        role: .destructive
      ) {
        Task { await store.deleteMemoryEntry(entry) }
      }
      Button(
        String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle),
        role: .cancel
      ) {}
    } message: { _ in
      Text(
        LocalizedStringResource(
          "memory.delete.confirm.message",
          defaultValue: "The memory entry is removed. This can’t be undone.",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ))
    }
  }

  private func openComposer(for entry: MemoryEntry?, discardingChanges: Bool = false) {
    if store.beginEditingMemory(entry, discardingChanges: discardingChanges) {
      isComposerPresented = entry == nil
    } else {
      requestedEntryKey = entry?.key
      confirmsDiscard = true
    }
  }

  private func deleteMemoryDialogTitle(_ entry: MemoryEntry) -> String {
    String(
      format: String(
        localized: "memory.delete.confirm.title",
        defaultValue: "Delete memory \u{201C}%@\u{201D}?",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      ),
      entry.displayTitle
    )
  }

  // MARK: - Header

  private var header: some View {
    MemoryReadingLane {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
        Text(
          String(
            localized: "sidebar.item.memory", defaultValue: "Memory", table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .font(.system(.largeTitle, design: .serif).weight(.semibold))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("memory.header.identity")
        Text(
          String(
            localized: "memory.workspace.subtitle",
            defaultValue: "What the assistant remembers about you. You can add or edit entries too.",
            table: "Localizable",
            bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(.secondary)
        .lineLimit(3)
        .accessibilityIdentifier("memory.header.subtitle")
      }
      .padding(.vertical, LorvexDesign.Spacing.l)
      .padding(.horizontal, LorvexDesign.Spacing.m)
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
  }

  // MARK: - Composer

  /// The add/edit composer, shown above the list only while an entry is being
  /// added or edited (or a draft still holds text), so the default view is the
  /// list itself rather than a permanent empty editor. It sits above the list
  /// so editing always has a visible target and consecutive adds flow without
  /// scrolling.
  private var composerRegion: some View {
    MemoryReadingLane {
      MemoryComposerCard(
        store: store,
        cancelCreate: {
          store.clearMemoryDraft()
          isComposerPresented = false
        },
        onSaved: { isComposerPresented = false }
      )
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.bottom, LorvexDesign.Spacing.s)
  }

  // MARK: - Entries

  @ViewBuilder
  private var entriesArea: some View {
    let entries = store.filteredMemoryEntries
    if store.memory == nil {
      MemoryReadingLane {
        LorvexSkeletonRows(count: 3)
          .padding(.horizontal, LorvexDesign.Spacing.l)
          .padding(.vertical, LorvexDesign.Spacing.s)
      }
      .frame(maxHeight: .infinity, alignment: .top)
    } else if isEmptyWorkspace {
      if showsComposer {
        Spacer(minLength: 0)
      } else {
        WorkspaceInvitation(
          minutes: store.nowMinutesInProductDay ?? 720,
          context: String(
            localized: "memory.empty.title", defaultValue: "No Memory Entries", table: "Localizable",
            bundle: LorvexL10n.bundle),
          line: String(
            localized: "memory.empty.description", defaultValue: "What should your assistant remember?",
            table: "Localizable", bundle: LorvexL10n.bundle),
          actionTitle: newMemoryTitle, symbol: "plus", identifier: "memory.empty.add", action: newMemory)
      }
    } else if entries.isEmpty {
      LorvexEmptyStatePanel(
        title: String(
          localized: "memory.empty.search_title", defaultValue: "No Matching Memory Entries", table: "Localizable",
          bundle: LorvexL10n.bundle),
        message: String(
          localized: "memory.empty.search_description",
          defaultValue: "No memory entry matches your search.",
          table: "Localizable",
          bundle: LorvexL10n.bundle),
        systemImage: "magnifyingglass",
        tint: .secondary
      ) {
        Button {
          store.searchText = ""
        } label: {
          Label(
            String(
              localized: "common.clear_search", defaultValue: "Clear Search", table: "Localizable",
              bundle: LorvexL10n.bundle),
            systemImage: "xmark.circle")
        }
        .accessibilityIdentifier("memory.empty.clearSearch")
      }
    } else {
      entriesList(entries)
    }
  }

  @FocusState private var focusedEntryID: String?

  private func entriesList(_ entries: [MemoryEntry]) -> some View {
    let order = entries.map(\.id)
    let query = store.trimmedSearchText
    let editingKey = store.memoryEditingKey
    return LorvexScrollView {
      MemoryReadingLane {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            MemoryEntryRow(
              entry: entry,
              query: query,
              isEditing: entry.key == editingKey,
              edit: { openComposer(for: entry) },
              delete: { entryPendingDeletion = entry }
            )
            .lorvexArrowKeyFocus(
              id: entry.id, order: order, focus: $focusedEntryID
            )
            .overlay(alignment: .top) {
              if index > 0 || editingKey == nil {
                Divider().padding(.horizontal, LorvexDesign.Spacing.m)
              }
            }
          }
        }
      }
      // Padded outside the lane, like the header's chrome, so the rows start
      // under the header's title at every window width.
      .padding(.horizontal, LorvexDesign.Spacing.l)
      .padding(.bottom, LorvexDesign.Spacing.l)
    }
    .accessibilityIdentifier("memory.list")
  }

  var isEmptyWorkspace: Bool { store.memory != nil && store.memoryEntries.isEmpty }

  private var newMemoryTitle: String {
    String(
      localized: "memory.composer.title", defaultValue: "New Memory", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private func newMemory() { openComposer(for: nil) }

  private var showsComposer: Bool {
    store.memoryEditingKey != nil || store.memoryEditConflict != nil
      || isComposerPresented
      || !store.memoryKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !store.memoryContentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
}

/// A note reads as prose, so give it the same measure in the heading,
/// open editor and scrolling list, even on a full-width desktop.
private struct MemoryReadingLane<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: 720, alignment: .leading)
      .frame(maxWidth: .infinity)
  }
}
