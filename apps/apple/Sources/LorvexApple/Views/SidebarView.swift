import SwiftUI
import LorvexCore

enum SidebarRowSelection: Hashable {
    case destination(SidebarSelection)
    case listScope(LorvexList.ID)
}

// MARK: - View

struct SidebarView: View {
    @Bindable var store: AppStore
    // Shared with the list section in SidebarListSection.swift, so these are
    // module-internal rather than private (the AppStore multi-file split pattern).
    @State var isShowingCreateList = false
    @State var editingList: LorvexList?
    @State var dropTargetedRow: SidebarRowSelection?
    @State var listPendingDeletion: LorvexList?
    @State private var pick = SidebarPick()
    @Environment(\.openWindow) var openWindow
    @Environment(\.undoManager) var undoManager

    var body: some View {
        VStack(spacing: 0) {
            sidebarList
            utilitiesFooter
        }
        .frame(
            minWidth: SidebarMetrics.columnMinWidth,
            idealWidth: SidebarMetrics.columnIdealWidth,
            maxWidth: SidebarMetrics.columnMaxWidth
        )
        .sheet(isPresented: $isShowingCreateList) {
            CreateListSheet(store: store, isPresented: $isShowingCreateList)
        }
        .sheet(item: $editingList) { list in
            EditListSheet(
                list: list,
                store: store,
                isPresented: Binding(
                    get: { editingList != nil },
                    set: { if !$0 { editingList = nil } }
                )
            )
        }
    }

    private var sidebarList: some View {
        withListDeletionDialog(
            List(selection: sidebarSelection) {
                planSection
                listScopeSection
                archivedListScopeSection
            }
            .listStyle(.sidebar)
        )
        .accessibilityIdentifier("sidebar.list")
    }

    // MARK: - Selection → navigation

    /// The row shown as selected: the one just picked, until its workspace
    /// opens, and otherwise the store's workspace and list scope.
    private var currentRow: SidebarRowSelection { pick.row(in: store) }

    /// The row the native selection highlight lands on. `nil` when the current
    /// workspace has no source-list row (Memory, the Lists catalog), so the
    /// list simply shows nothing selected.
    var selectedRow: SidebarRowSelection? {
        if case .destination(let destination) = currentRow,
            !SidebarSelection.sidebarGroups.contains(where: { $0.items.contains(destination) })
        {
            return nil
        }
        return currentRow
    }

    /// Two-way binding for `List(selection:)`. Reads `selectedRow`; a user
    /// selection (click, arrow-key move, type-select) picks the row, so
    /// selecting a row *is* navigating, the Mail/Notes source-list convention. A
    /// nil write (a rare deselect) is ignored — the sidebar always reflects a
    /// live workspace.
    private var sidebarSelection: Binding<SidebarRowSelection?> {
        Binding(
            get: { selectedRow },
            set: { newValue in
                if let newValue { pick.pick(newValue, in: store) }
            }
        )
    }

    // MARK: - Destination sections

    private var planSection: some View {
        Section {
            destinationRows(.plan)
        }
    }

    @ViewBuilder
    private func destinationRows(_ kind: SidebarGroupKind) -> some View {
        if let group = SidebarSelection.sidebarGroups.first(where: { $0.kind == kind }) {
            ForEach(group.items) { item in
                destinationRow(item)
            }
        }
    }

    /// One destination row. Today also takes dropped tasks, which are planned
    /// for today; the other destinations are places to open, not to drop on.
    @ViewBuilder
    private func destinationRow(_ item: SidebarSelection) -> some View {
        let row = SidebarListRow {
            Image(systemName: item.systemImage)
        } title: {
            Text(item.macOSLocalizedTitle)
        }
        .listRowInsets(SidebarMetrics.rowInsets)
        .tag(SidebarRowSelection.destination(item))
        .accessibilityIdentifier("sidebar.\(item.rawValue)")
        if item == .today {
            row.taskDropTarget(
                SidebarRowSelection.destination(.today), targeted: $dropTargetedRow,
                outset: SidebarMetrics.capsuleOutset, cornerRadius: LorvexDesign.Radius.m
            ) { ids in
                Task { await store.planTasksForToday(ids: ids) }
            }
        } else {
            row
        }
    }

    // MARK: - Footer

    /// The two places that don't belong to a scrolling group, pinned so they
    /// never scroll away behind a long list of lists: Memory, what the assistant
    /// remembers, which is not a daily workspace but must always be findable and
    /// shows its selection here while open; and Settings, which opens its own
    /// window. The command palette is intentionally absent: it is an action, not
    /// a place, and stays reachable through ⌘K and the File menu rather than
    /// occupying a sidebar row (which no native Mac app does).
    private var utilitiesFooter: some View {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            Button {
                pick.pick(.destination(.memory), in: store)
            } label: {
                SidebarFooterRow(isSelected: currentRow == .destination(.memory)) {
                    Image(systemName: SidebarSelection.memory.systemImage)
                } title: {
                    Text(SidebarSelection.memory.macOSLocalizedTitle)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: SidebarSelection.memory.macOSLocalizedTitle))
            .accessibilityAddTraits(currentRow == .destination(.memory) ? .isSelected : [])
            .accessibilityIdentifier("sidebar.memory")

            SettingsLink {
                SidebarFooterRow {
                    Image(systemName: "gearshape")
                } title: {
                    Text(LocalizedStringResource("sidebar.settings", defaultValue: "Settings", table: "Localizable", bundle: LorvexL10n.bundle))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "sidebar.settings", defaultValue: "Settings", table: "Localizable", bundle: LorvexL10n.bundle))
            .accessibilityIdentifier("sidebar.settings")
        }
        .padding(.horizontal, SidebarMetrics.capsuleInset)
        .padding(.top, LorvexDesign.Spacing.sm)
        .padding(.bottom, LorvexDesign.Spacing.s)
        .overlay(alignment: .top) {
            Divider()
                .opacity(0.45)
        }
    }
}
