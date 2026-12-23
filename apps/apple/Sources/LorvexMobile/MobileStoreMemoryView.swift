import LorvexCore
import SwiftUI

/// Full-screen Memory workspace for iPhone/iPad: every memory entry with
/// search, batch selection, and delete. New entries are drafted in the New
/// Memory sheet; existing ones open the editor sheet.
@MainActor
public struct MobileStoreMemoryView: View {
  @Bindable var store: MobileStore
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @State private var batch = MobileCatalogSelection<MemoryEntry.ID>()
  @State private var isBatchSelecting = false
  /// The entry whose row is asking for a delete confirmation. Each row carries
  /// the dialog and presents it only while this holds that row's entry.
  @State private var entryPendingDeletion: MemoryEntry?
  @State private var editingEntry: MemoryEntry?
  @State private var isComposingMemory = false

  public init(store: MobileStore) {
    self.store = store
  }

  public var body: some View {
    Group {
      if store.memory?.entries.isEmpty == true, !isBatchSelecting,
        !LorvexCatalogSearch.isFiltering(batch.text)
      {
        MobileCatalogInvitation(
          minutes: store.nowMinutesInProductDay ?? 720,
          title: String(
            localized: "memory.empty.no_entries", defaultValue: "No Memory Entries",
            table: "Localizable", bundle: MobileL10n.bundle),
          question: String(
            localized: "memory.empty.description",
            defaultValue: "What should your assistant remember?", table: "Localizable", bundle: MobileL10n.bundle),
          buttonTitle: newMemoryTitle, identifier: "mobileMemory.first.create"
        ) { isComposingMemory = true }
        .disabled(store.isSavingMemory)
      } else {
        catalog
      }
    }
    .navigationTitle(MobileDestination.memory.title)
    .task {
      if store.memory == nil {
        await store.loadMemorySnapshot()
      }
    }
    .task(id: allMemoryKeys) {
      if let selectedMemoryKey = store.selectedMemoryKey,
        !allMemoryEntries.contains(where: { $0.id == selectedMemoryKey })
      {
        store.selectMemoryEntry(nil)
      }
      if allMemoryEntries.isEmpty {
        lorvexAnimated(LorvexDesign.Motion.standard) { isBatchSelecting = false }
      }
    }
    .onChange(of: isBatchSelecting ? memoryEntries.map(\.id) : []) { _, matches in
      batch.ids.formIntersection(matches)
    }
    .refreshable {
      await store.refresh()
      await store.loadMemorySnapshot()
    }
    .sheet(item: $editingEntry) { entry in
      MobileStoreMemoryEditorSheet(store: store, entry: entry)
    }
    .sheet(isPresented: $isComposingMemory, onDismiss: store.clearMemoryDraft) {
      MobileStoreMemoryComposerSheet(store: store)
    }
    #if DEBUG
      .onAppear {
        // Dev/QA only: the `lorvex://memorycomposer` screenshot hook raises the
        // New Memory sheet so it can be captured without a tap.
        if CommandLine.arguments.contains("-lorvexSeedSampleData"),
          CommandLine.arguments.contains("-lorvexStaleMemoryEditor")
        {
          // Same key as the seeded note, seen before a peer changed it.
          editingEntry = MemoryEntry(key: "working_hours", content: "Focus in the morning.", updatedAt: "")
        } else if MobileMemoryDebugState.takePresentsComposerOnAppear() {
          isComposingMemory = true
        }
      }
    #endif
    .safeAreaInset(edge: .bottom) {
      if isBatchSelecting, !batch.ids.isEmpty {
        let selected = batch.selected(in: memoryEntries)
        let count = String(
          localized: "memory.batch.selected_count", defaultValue: "\(selected.count) selected",
          table: "Localizable", bundle: MobileL10n.bundle)
        MobileBatchActionBar(
          selectedCount: selected.count,
          countText: count,
          deleteLabel: String(
            localized: "common.delete", defaultValue: "Delete", table: "Localizable",
            bundle: MobileL10n.bundle),
          confirmationTitle: selected.count == 1
            ? MobileMemoryDeleteCopy.title(for: selected[0]) : MobileMemoryDeleteCopy.batchTitle,
          confirmationMessage: mobileBatchDeleteMessage(
            MobileMemoryDeleteCopy.message, titles: selected.map(\.displayTitle), count: count),
          canDelete: !selected.isEmpty,
          isBusy: store.isSavingMemory,
          accessibilityID: "mobileMemory.batch.bar",
          clear: { batch.ids.removeAll() },
          delete: { Task { await deleteSelectedMemory() } }
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .accessibilityIdentifier("mobileMemory.root")
  }

  private var catalog: some View {
    Group {
      if horizontalSizeClass == .regular {
        regularBody
      } else {
        compactBody
      }
    }
    .toolbar {
      Button {
        toggleBatchSelection()
      } label: {
        // Words, as Mail and Files write them: a glyph here would repeat the
        // Tasks tab's checklist and read as a jump to Tasks.
        Text(batchSelectionTitle)
      }
      // Done stays available even when the search has no matches.
      .disabled(!isBatchSelecting && (store.memory == nil || memoryEntries.isEmpty))
      .lorvexToolbarHoverEffect()
      .accessibilityIdentifier("mobileMemory.batch.toggle")

      if !isBatchSelecting {
        Button {
          isComposingMemory = true
        } label: {
          Label(newMemoryTitle, systemImage: "plus")
        }
        .lorvexToolbarHoverEffect()
        .disabled(store.isSavingMemory)
        .accessibilityIdentifier("mobileMemory.new")
      }
    }
    .mobileCatalogSearch(
      text: $batch.text,
      prompt: String(
        localized: "memory.search.prompt", defaultValue: "Search memory", table: "Localizable",
        bundle: MobileL10n.bundle)
    )
  }

  @ViewBuilder
  private var compactBody: some View {
    regularList
  }

  private var regularBody: some View {
    MobileAdaptiveListDetail(selection: memorySelection, first: isBatchSelecting ? nil : memoryEntries.first?.id) {
      regularList
    } detail: { id in
      if let entry = allMemoryEntries.first(where: { $0.id == id }) {
        detailPanel(for: entry)
      } else {
        placeholder
      }
    } placeholder: {
      placeholder
    }
  }

  private var regularList: some View {
    List(selection: memorySelection) {
      catalogSection
    }
    // Focusable like the Tasks list, so a selected row shows the focus
    // system's quiet fill; the accent fill of a list outside the focus system
    // hides the row's own tint and its trailing control.
    .focusable()
  }

  private var catalogSection: some View {
    Section {
      if store.memory == nil {
        MobileSkeletonRows(count: 4)
      } else if memoryEntries.isEmpty {
        MobileEmptyState.search(text: batch.text)
      } else {
        ForEach(memoryEntries) { entry in
          catalogRow(for: entry)
            .buttonStyle(.plain)
            .lorvexRowHoverEffect()
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
              memoryEditAction(entry)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
              memoryDeleteSwipeAction(entry)
            }
            .contextMenu {
              memoryEditAction(entry)
              memoryDeleteAction(entry)
            }
            .mobileDeleteConfirmation(
              of: entry, pending: $entryPendingDeletion,
              title: MobileMemoryDeleteCopy.title(for: entry), message: MobileMemoryDeleteCopy.message
            ) { entry in
              deleteMemoryEntry(entry)
            }
            .tag(entry.id)
        }
      }
    }
  }

  private func detailPanel(for entry: MemoryEntry) -> some View {
    MobileMemoryDetailPanel(
      entry: entry,
      isSaving: store.isSavingMemory,
      edit: { presentEditor(for: entry) },
      delete: { deleteMemoryEntry(entry) }
    )
  }

  @ViewBuilder
  private func catalogRow(for entry: MemoryEntry) -> some View {
    if isBatchSelecting {
      Button {
        batch.toggle(entry.id)
      } label: {
        batchSelectableRow(for: entry)
      }
      .accessibilityAddTraits(batch.ids.contains(entry.id) ? .isSelected : [])
      .accessibilityIdentifier("mobileMemory.selectable.\(entry.id)")
    } else if horizontalSizeClass == .regular {
      Button {
        store.selectMemoryEntry(entry.id)
      } label: {
        batchSelectableRow(for: entry)
      }
    } else {
      NavigationLink(value: MobileRoute.memoryEntry(entry.id)) {
        batchSelectableRow(for: entry)
      }
    }
  }

  @ViewBuilder private var placeholder: some View {
    if isBatchSelecting || memoryEntries.isEmpty {
      Color.clear.accessibilityHidden(true)
    } else {
      MobileEmptyState(
        icon: "brain",
        title: String(
          localized: "memory.detail.empty.title", defaultValue: "Select a Memory",
          table: "Localizable", bundle: MobileL10n.bundle),
        message: String(
          localized: "memory.detail.empty.description",
          defaultValue: "Choose a memory to read it.", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .detailPlaceholder()
    }
  }

  private var memorySelection: Binding<MemoryEntry.ID?> {
    Binding(
      get: { store.selectedMemoryKey },
      set: { store.selectMemoryEntry($0) }
    )
  }

  private var memoryEntries: [MemoryEntry] {
    LorvexCatalogSearch.memory(allMemoryEntries, query: batch.text)
  }

  private var allMemoryEntries: [MemoryEntry] {
    store.memory?.entries ?? []
  }

  private var allMemoryKeys: [MemoryEntry.ID] {
    allMemoryEntries.map(\.id)
  }

  private var batchSelectionTitle: String {
    isBatchSelecting
      ? String(
        localized: "common.done", defaultValue: "Done", table: "Localizable",
        bundle: MobileL10n.bundle)
      : String(
        localized: "memory.batch.select", defaultValue: "Select", table: "Localizable",
        bundle: MobileL10n.bundle)
  }

  private func batchSelectableRow(for entry: MemoryEntry) -> some View {
    MobileBatchSelectableRow(
      isBatchSelecting: isBatchSelecting,
      isSelected: batch.ids.contains(entry.id),
      selectionLabel: String(
        localized: "memory.batch.select_memory", defaultValue: "Select memory",
        table: "Localizable", bundle: MobileL10n.bundle)
    ) {
      MobileMemoryCatalogRow(entry: entry, query: batch.text)
    }
  }

  private func toggleBatchSelection() {
    lorvexAnimated(LorvexDesign.Motion.standard) {
      isBatchSelecting.toggle()
      if !isBatchSelecting {
        batch.ids.removeAll()
      }
    }
  }

  private func deleteSelectedMemory() async {
    guard await store.deleteMemoryEntries(batch.selected(in: memoryEntries)) else { return }
    batch.ids.removeAll()
    lorvexAnimated(LorvexDesign.Motion.standard) {
      isBatchSelecting = false
    }
  }

  private func deleteMemoryEntry(_ entry: MemoryEntry) {
    Task { await store.deleteMemoryEntry(entry) }
  }

  private func presentEditor(for entry: MemoryEntry) {
    // The editor sheet owns its own draft seeded from `entry`; the New Memory
    // sheet's draft lives in the store, so a half-typed new entry survives
    // opening the editor for another one.
    editingEntry = entry
  }

  private func memoryEditAction(_ entry: MemoryEntry) -> some View {
    Button {
      presentEditor(for: entry)
    } label: {
      Label(
        String(
          localized: "common.edit", defaultValue: "Edit", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "pencil")
    }
    .tint(LorvexDesign.Palette.accent)
    .disabled(store.isSavingMemory)
    .accessibilityIdentifier("mobileMemory.edit.\(entry.key)")
  }

  /// The context-menu delete: it asks first, from the row, and the menu's
  /// `destructive` role draws it red.
  private func memoryDeleteAction(_ entry: MemoryEntry) -> some View {
    Button(role: .destructive) {
      entryPendingDeletion = entry
    } label: {
      Label(
        String(
          localized: "common.delete", defaultValue: "Delete", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "trash")
    }
    .disabled(store.isSavingMemory)
    .accessibilityIdentifier("mobileMemory.delete.\(entry.key)")
  }

  /// The swipe delete: the same request as ``memoryDeleteAction(_:)``, drawn red
  /// by a tint rather than by the `destructive` role, which would collapse the
  /// row and close the confirmation attached to it.
  private func memoryDeleteSwipeAction(_ entry: MemoryEntry) -> some View {
    Button {
      entryPendingDeletion = entry
    } label: {
      Label(
        String(
          localized: "common.delete", defaultValue: "Delete", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "trash")
    }
    .mobileDestructiveSwipeStyle()
    .disabled(store.isSavingMemory)
    .accessibilityIdentifier("mobileMemory.delete.\(entry.key)")
  }

  private var newMemoryTitle: String {
    String(
      localized: "memory.new", defaultValue: "New Memory", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
}
