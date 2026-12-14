"""Source-shape rules for presentation."""

RULES = [
    # --- repoProductionSourcesDoNotContainRemovedFreeformCaptureFeature ---
    ('tree_absent_token',),
    # --- everyAnimationHonorsReduceMotion ---
    # SwiftUI does not gate its animation drivers on Reduce Motion, so every
    # animation runs through the helpers in LorvexReduceMotion.swift (lorvexAnimated,
    # reduceMotionAnimation, reduceMotionBounce, reduceMotionPop) on every platform.
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexReduceMotion.swift'), 'WKAccessibilityIsReduceMotionEnabled()'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexReduceMotion.swift'), 'UIAccessibility.isReduceMotionEnabled'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexReduceMotion.swift'), 'NSWorkspace.shared.accessibilityDisplayShouldReduceMotion'),
    ('absent_except', ('dir', 'Sources', True), 'withAnimation(', ['Sources/LorvexCore/Support/LorvexReduceMotion.swift']),
    ('absent_except', ('dir', 'Sources', True), 'withAnimation {', ['Sources/LorvexCore/Support/LorvexReduceMotion.swift']),
    ('absent_except', ('dir', 'Sources', True), '.animation(', ['Sources/LorvexCore/Support/LorvexReduceMotion.swift']),
    ('absent_except', ('dir', 'Sources', True), '.symbolEffect(.bounce', ['Sources/LorvexCore/Support/LorvexReduceMotion.swift']),
    ('file_missing', 'Sources/LorvexApple/Support/LorvexReduceMotion.swift'),
    # --- sheetBindingsNeverForceUnwrapAnOptionalSource ---
    # SwiftUI's failable Binding(_:) force-unwraps its optional source on every read, and a
    # sheet that is closing still reads its bindings once more, so clearing the source to close
    # the sheet traps. Sheets unwrap through Binding(unwrapping:) (MobileOptionalBinding.swift),
    # which answers late reads and ignores late writes.
    ('absent', ('dir', 'Sources', True), 'Binding($'),
    # A scroll view of the Mac app or the shared views is a LorvexScrollView,
    # whose always-shown scroll bar draws no opaque track over the page.
    ('absent_except', ('dir', 'Sources/LorvexApple', True), ' ScrollView {', []),
    ('absent_except', ('dir', 'Sources/LorvexApple', True), ' ScrollView(', []),
    ('absent_except', ('dir', 'Sources/LorvexCore', True), ' ScrollView {', ['Sources/LorvexCore/Support/LorvexScrollView.swift']),
    ('absent_except', ('dir', 'Sources/LorvexCore', True), ' ScrollView(', ['Sources/LorvexCore/Support/LorvexScrollView.swift']),
    # --- mobileWorkspaceLoadingStatesDoNotReuseEmptyStates ---
    ('contains', ('file', 'Sources/LorvexMobile/MobileStoreTasksHomeView.swift'), 'MobileSkeletonRows'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileStoreHabitsView.swift'), 'MobileSkeletonRows'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileStoreMemoryView.swift'), 'MobileSkeletonRows'),
    # --- macOSWorkspacesShowNoTransientLoadingPill ---
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), 'lorvexLoadingOverlay'),
    # --- macOSViewsUseTypographyRolesNotBareTextStyles ---
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), '.font(.caption'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), '.font(.footnote'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), '.font(.headline'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), '.font(.body'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), '.font(.callout'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), '.font(.subheadline'),
    # --- mobilePrimarySurfacesAvoidFixedPointHeroFonts ---
    ('absent', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), '.font(.system(size:'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), '.font(.system(size:'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileSetupWizard.swift'), '.font(.system(size:'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), 'Font.system(size:'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), 'Font.system(size:'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileSetupWizard.swift'), 'Font.system(size:'),
    # --- mobileDetailPanelsUseTypographyTokens ---
    ('absent', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), '.font(.largeTitle'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), '.font(.largeTitle'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileTaskDetailContent.swift'), '.font(.largeTitle'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), '.font(.title2'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), '.font(.title2'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileTaskDetailContent.swift'), '.font(.title2'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), '.font(.title3'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), '.font(.title3'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileTaskDetailContent.swift'), '.font(.title3'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), '.font(.headline'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), '.font(.headline'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileTaskDetailContent.swift'), '.font(.headline'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileHabitDetailPanel.swift'), 'LorvexDesign.Typography'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileMemoryDetailPanel.swift'), 'LorvexDesign.Typography'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileTaskDetailContent.swift'), 'LorvexDesign.Typography'),
    # --- mobileMemoryRowsUseTypographyTokens ---
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryCatalogRow.swift'), '.font(.headline)'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryCatalogRow.swift'), '.font(.subheadline)'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileMemoryCatalogRow.swift'), '.font(.caption2)'),
    # --- mobileReminderPresetChipsUseTypographyTokens ---
    # --- mobileDependencyEditorsUseTypographyTokens ---
    ('absent', ('file', 'Sources/LorvexMobile/MobileDependencyField.swift'), '.font(.caption'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileDependencyPicker.swift'), '.font(.caption'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileDependencyField.swift'), '.font(.callout'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileDependencyPicker.swift'), '.font(.callout'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileDependencyField.swift'), 'LorvexDesign.Typography'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileDependencyPicker.swift'), 'LorvexDesign.Typography'),
    # --- mobileTagTokenFieldUsesTypographyTokens ---
    ('absent', ('file', 'Sources/LorvexMobile/MobileTagTokenField.swift'), '.font(.caption'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileTagTokenField.swift'), '.font(.callout'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileTagTokenField.swift'), 'LorvexDesign.Typography.primaryText'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileTagTokenField.swift'), 'LorvexDesign.Typography.tertiaryText'),
    # --- mobileRecurrenceEditorUsesTypographyTokens ---
    ('absent', ('file', 'Sources/LorvexMobile/MobileStoreRecurrenceEditor.swift'), '.font(.subheadline'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileStoreRecurrenceEditor.swift'), '.font(.footnote)'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileStoreRecurrenceEditor.swift'), 'LorvexDesign.Typography.tertiaryText'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileStoreRecurrenceEditor.swift'), 'MobileWeekdayPicker('),
    ('contains', ('file', 'Sources/LorvexMobile/MobileHabitCadenceEditor.swift'), 'LorvexDesign.Typography.secondaryText.weight(.semibold)'),
    # --- mobilePlainTextEditorUsesTypographyTokens ---
    ('absent', ('file', 'Sources/LorvexMobile/MobilePlainTextEditor.swift'), '.font(.body)'),
    ('contains', ('file', 'Sources/LorvexMobile/MobilePlainTextEditor.swift'), 'LorvexDesign.Typography.primaryText'),
    ('contains', ('file', 'Sources/LorvexMobile/MobilePlainTextEditor.swift'), 'TextEditor(text: $text)'),
    ('absent', ('file', 'Sources/LorvexMobile/MobilePlainTextEditor.swift'), 'Picker('),
    ('absent', ('file', 'Sources/LorvexMobile/MobilePlainTextEditor.swift'), 'MarkdownNoteView('),
    # --- everyClickOnlyViewHasAKeyboardPath ---
    # A view that reacts only to a click takes a focus stop and Return/Space
    # through lorvexKeyboardActivation, which carries all three pieces itself.
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexKeyboardActivation.swift'), 'focusable(true)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexKeyboardActivation.swift'), '.onKeyPress(.return)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexKeyboardActivation.swift'), '.onKeyPress(.space)'),
    # Every `.onTapGesture` in the Mac app is paired with a keyboard activation in
    # its file. The listed files hold one tap each that needs none: the month cell's
    # task chips sit inside a cell that is itself the focus stop, the week grid's
    # empty-area tap creates an event (New Event is the keyboard path), quick-add
    # and checklist taps only focus fields that Tab reaches, the toast and the
    # milestone card dismiss themselves, and the all-day strip's edge resets on a
    # double-click while VoiceOver moves it as a slider, a row at a time.
    ('paired', ('dir', 'Sources/LorvexApple', True), '.onTapGesture', '.lorvexKeyboardActivation', {
        'Sources/LorvexApple/Views/CalendarMonthGridDayCell.swift': 1,
        'Sources/LorvexApple/Views/CalendarWeekGridAllDayRows.swift': 1,
        'Sources/LorvexApple/Views/CalendarWeekGridView.swift': 1,
        'Sources/LorvexApple/Views/HabitMilestoneCelebrationView.swift': 1,
        'Sources/LorvexApple/Views/LorvexToast.swift': 1,
        'Sources/LorvexApple/Views/QuickAddRow.swift': 1,
        'Sources/LorvexApple/Views/TaskDetailChecklistSection.swift': 1,
    }),
    # Delete and Forward Delete on a focused row or card go through
    # lorvexDeleteKey; each user of it asks before it removes anything.
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexKeyboardActivation.swift'), '.onKeyPress(.delete)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexKeyboardActivation.swift'), '.onKeyPress(.deleteForward)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryEntryRow.swift'), '.lorvexDeleteKey(delete)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), '.lorvexDeleteKey { isShowingDeleteConfirmation = true }'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CalendarWeekGridEventBlock.swift'), '.lorvexDeleteKey { requestDeleteEvent(block.event) }'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CalendarWeekGridChrome.swift'), '.lorvexDeleteKey { requestDeleteEvent(event) }'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CalendarMonthGridDayCell.swift'), '.lorvexDeleteKey { onDeleteEvent(event) }'),
    ('contains', ('file', 'Sources/LorvexApple/Views/TodayScheduleSection.swift'), '.lorvexDeleteKey { eventActions?.requestDelete(event) }'),
    # --- macOSCoreWorkspaceEmptyStatesUseCalmPanel ---
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'struct LorvexEmptyStatePanel'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'struct LorvexEmptyStateModel'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'struct LorvexEmptyStateAction'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'enum LorvexEmptyStateActionStyle'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'enum LorvexEmptyStatePanelStyle'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'let style: LorvexEmptyStatePanelStyle'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'style: LorvexEmptyStatePanelStyle = .panel'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'init(model: LorvexEmptyStateModel)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'LorvexListIconView('),
    ('absent', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'Image(systemName: systemImage)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'Label(chip.title, systemImage: chip.systemImage)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'LorvexFlowLayout('),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), '.accessibilityIdentifier("lorvex.emptyState.panel")'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'content.lorvexInsetPanel(padding: contentPadding, hugsContent: true)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'case .inline:\n          content.padding(contentPadding)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'case .panel: 44'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'case .inline: 36'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'case .panel: 640'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'case .inline: 360'),
    ('absent', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), '.thinMaterial'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), '.padding(outerPadding)\n    .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), '.frame(maxWidth: .infinity, maxHeight: .infinity)\n    .padding(outerPadding)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexEmptyStatePanel.swift'), 'EmptyView()'),
    ('contains', ('file', 'Sources/LorvexApple/Views/TasksWorkspaceView.swift'), 'LorvexEmptyStatePanel('),
    ('contains', ('file', 'Sources/LorvexApple/Views/HabitsWorkspaceView.swift'), 'LorvexEmptyStatePanel('),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListsWorkspaceView.swift'), 'LorvexEmptyStatePanel('),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListDetailPane.swift'), 'LorvexEmptyStatePanel('),
    ('absent', ('file', 'Sources/LorvexApple/Views/TodayView.swift'), 'ContentUnavailableView'),
    ('absent', ('file', 'Sources/LorvexApple/Views/TasksWorkspaceView.swift'), 'ContentUnavailableView'),
    ('absent', ('file', 'Sources/LorvexApple/Views/HabitsWorkspaceView.swift'), 'ContentUnavailableView'),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListsWorkspaceView.swift'), 'ContentUnavailableView'),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListDetailPane.swift'), 'ContentUnavailableView'),
    # --- macOSCommandPaletteUsesTypographyTokens ---
    ('contains', ('file', 'Sources/LorvexApple/Views/CommandPaletteView.swift'), 'LorvexDesign.Typography.primaryText'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CommandPaletteView.swift'), 'LorvexDesign.Typography.secondaryText'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CommandPaletteView.swift'), 'LorvexDesign.Typography.tertiaryText.weight(.semibold)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CommandPaletteResultRow.swift'), 'LorvexDesign.Typography.secondaryText'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CommandPaletteResultRow.swift'), 'LorvexDesign.Typography.tertiaryText'),
    ('contains', ('file', 'Sources/LorvexApple/Views/CommandPaletteResultRow.swift'), 'LorvexDesign.Typography.secondaryText.weight(.medium)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/CommandPaletteView.swift'), '.font(.caption'),
    ('absent', ('file', 'Sources/LorvexApple/Views/CommandPaletteResultRow.swift'), '.font(.callout'),
    # --- macOSDraftSheetsShareOneChromePrimitive ---
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), 'struct DraftSheetHeader: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), 'struct DraftSheetPanel<Content: View>: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), 'struct DraftSheetField<Content: View>: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), 'struct DraftSheetControlRow<Content: View>: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), 'LorvexDesign.Typography.primaryEmphasis'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), 'LorvexDesign.Typography.tertiaryText.weight(.medium)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), '.lorvexInsetPanel()'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), '.lorvexInsetPanel(padding: LorvexDesign.Spacing.s)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/DraftSheetChrome.swift'), '.quaternary.opacity('),
    # --- macOSInlineQuickAddReplacesQuickCapturePopup ---
    ('file_missing', 'Sources/LorvexApple/Views/QuickCaptureView.swift'),
    ('file_missing', 'Sources/LorvexApple/Views/LorvexQuickCaptureWindowView.swift'),
    ('absent', ('file', 'Sources/LorvexApple/App/LorvexPrimaryScenes.swift'), 'LorvexWindowID.quickCapture'),
    ('absent', ('file', 'Sources/LorvexApple/App/LorvexPrimaryScenes.swift'), 'LorvexQuickCaptureWindowView'),
    ('contains', ('file', 'Sources/LorvexApple/Views/QuickAddRow.swift'), 'var focusToken: Int? = nil'),
    ('contains', ('file', 'Sources/LorvexApple/Views/QuickAddRow.swift'), '.onChange(of: focusToken, initial: true)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/QuickAddRow.swift'), 'claimFocus?(token, draft) == true'),
    ('contains', ('file', 'Sources/LorvexApple/Views/QuickAddRow.swift'), r'.focusedSceneValue(\.focusWindowQuickAdd, focusAtEnd)'),
    ('contains', ('file', 'Sources/LorvexApple/App/LorvexAppCommands.swift'), 'if let focusWindowQuickAdd {'),
    # --- polishDocsDoNotCarryKnownStaleShellNotes ---
    ('absent', ('file', 'Sources/LorvexMobile/LorvexMobileStoreRootView.swift'), 'explicit refresh'),
    ('absent', ('file', 'Sources/LorvexMobile/LorvexMobileStoreRootView.swift'), 'third affordance was redundant'),
    ('absent', ('file', 'docs/design/wireframes/macos-shell.md'), 'detail (third) column is task-only'),
    ('absent', ('file', 'docs/design/POLISH_BACKLOG.md'), 'stale comment'),
    # --- macOSCatalogRowCommands ---
    ('absent', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), 'isShowingActions'),
    ('absent', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), '.accessibilityIdentifier("habit.action.edit")'),
    ('absent', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), '.accessibilityIdentifier("habit.action.delete")'),
    ('contains', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), 'struct HabitProgressRing: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), '.contextMenu { contextMenu }'),
    ('contains', ('file', 'Sources/LorvexApple/Views/HabitMomentumCard.swift'), 'Button(String(localized: "common.edit"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '.contextMenu { listCommands }'),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'systemName: "chevron.right"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'LorvexListIconView('),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'Image(systemName: list.icon ?? "folder")'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'private enum ListCatalogRowMetrics'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'private var rowBackground: AnyShapeStyle'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'let canMoveUp: Bool'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'let canMoveDown: Bool'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'let moveUp: () -> Void'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'let moveDown: () -> Void'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '"list_row.move_up"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '"list_row.move_down"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '.disabled(!canMoveUp)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '.disabled(!canMoveDown)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'LorvexDesign.Palette.hoverFill'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'AnyShapeStyle(Color.clear)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '.background(.quaternary.opacity(list.openCount == 0 ? 0.55 : 1), in: Capsule())'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), '"list_row.open_scope.help"'),
    # --- macOSGlobalErrorAlertUsesErrorTitle ---
    ('contains', ('file', 'Sources/LorvexApple/Support/ErrorAlert.swift'), '.alert('),
    ('contains', ('file', 'Sources/LorvexApple/Support/ErrorAlert.swift'), 'String(localized: "common.error"'),
    ('absent', ('file', 'Sources/LorvexApple/Support/ErrorAlert.swift'), '.alert("Lorvex"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/ContentView.swift'), '.lorvexErrorAlert(store)'),
    # --- macOSDetachedWindowPlaceholderUsesCalmPanel ---
    ('contains', ('file', 'Sources/LorvexApple/Views/DetachedWindowPlaceholder.swift'), 'LorvexEmptyStatePanel('),
    ('contains', ('file', 'Sources/LorvexApple/Views/DetachedWindowPlaceholder.swift'), '"detached_window.placeholder.chip"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DetachedWindowPlaceholder.swift'), 'openWindow(.main)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/DetachedWindowPlaceholder.swift'), '.accessibilityIdentifier("detachedWindow.openMain")'),
    ('absent', ('file', 'Sources/LorvexApple/Views/DetachedWindowPlaceholder.swift'), 'ContentUnavailableView'),
    # --- macOSViewsDoNotUseDefaultContentUnavailableViewChrome ---
    ('absent', ('dir', 'Sources/LorvexApple/Views', True), 'ContentUnavailableView'),
    # --- rowContextMenuExposesSomedayTransitions ---
    ('contains', ('file', 'Sources/LorvexApple/Views/WorkspaceTaskViews.swift'), '"task.action.move_to_someday"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/WorkspaceTaskViews.swift'), '"task.action.move_to_open"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/WorkspaceTaskViews.swift'), 'store.markSelectedTaskSomeday()'),
    # --- macOSLorvexCardSurfaceUsesTheCardDesignTokens ---
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'public func lorvexCard(padding: CGFloat = LorvexDesign.Spacing.cardPadding)'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'public func lorvexInsetPanel(\n    padding: CGFloat = LorvexDesign.Spacing.m, hugsContent: Bool = false\n  )'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'LorvexDesign.Palette.card'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'LorvexDesign.Palette.insetFill'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'LorvexDesign.Radius.card'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'LorvexDesign.Palette.separator'),
    ('absent', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), '.shadow('),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexCard.swift'), 'LorvexDesign.Spacing.cardPadding'),
    # --- macOSCardSurfacesRouteThroughLorvexCard ---
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryComposerCard.swift'), 'struct MemoryCard<Content: View>: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryComposerCard.swift'), 'content.lorvexCard()'),
    # --- macOSDeterminateProgressUsesTheCapsuleTrack ---
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexProgressBar.swift'), 'struct LorvexProgressBar: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexProgressBar.swift'), 'Capsule()'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexProgressBar.swift'), 'tint.gradient'),
    ('contains', ('file', 'Sources/LorvexApple/Views/HabitMilestoneProgressView.swift'), 'LorvexProgressBar('),
    ('contains', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'LorvexProgressBar('),
    ('absent', ('file', 'Sources/LorvexApple/Views/HabitMilestoneProgressView.swift'), 'ProgressView(value:'),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListDetailPane.swift'), 'ProgressView(value:'),
    ('absent', ('file', 'Sources/LorvexApple/Views/ListCatalogRow.swift'), 'ProgressView(value:'),
    # --- macOSMemoryFirstPaintUsesSkeletonInsteadOfSpinner ---
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), '.accessibilityIdentifier("memory.toolbar.add")'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), 'onSaved: { isComposerPresented = false }'),
    ('absent', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), '|| !store.memoryEntries.isEmpty'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryComposerCard.swift'), 'var onSaved: (() -> Void)? = nil'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexSkeletonRows.swift'), 'struct LorvexSkeletonRows: View'),
    ('contains', ('file', 'Sources/LorvexApple/Views/LorvexSkeletonRows.swift'), '.redacted(reason: .placeholder)'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), 'LorvexSkeletonRows(count: 3)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), 'ProgressView()'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), 'if showsComposer {'),
    ('absent', ('file', 'Sources/LorvexApple/Views/MemoryWorkspaceView.swift'), '.accessibilityIdentifier("memory.empty.add")'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryComposerCard.swift'), 'maxHeight: 96'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryComposerCard.swift'), 'var cancelCreate: (() -> Void)?'),
    ('contains', ('file', 'Sources/LorvexApple/Views/MemoryComposerCard.swift'), '.accessibilityIdentifier("memory.create.cancel")'),
    # --- macOSBareEmptyStatesRouteThroughTheDesignedPanel ---
    ('contains', ('file', 'Sources/LorvexApple/Views/DailyReviewReadOnlyView.swift'), 'LorvexEmptyStatePanel('),
    ('contains', ('file', 'Sources/LorvexApple/Views/DailyReviewReadOnlyView.swift'), 'style: .inline'),
    ('absent', ('file', 'Sources/LorvexApple/Views/DailyReviewReadOnlyView.swift'), 'Text(.lorvex("reviews.daily.readonly_empty"'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexJournalEntryBody.swift'), 'LabeledContent(label, value: word)'),
    ('absent', ('file', 'Sources/LorvexApple/Views/TaskDetailReminderSection.swift'), 'Text(.lorvex("task_detail.reminders.empty"'),
    ('contains', ('file', 'Sources/LorvexApple/Views/SettingsActivitySections.swift'), 'settings.activity.no_changelog_entries.title'),
    ('contains', ('file', 'Sources/LorvexApple/Views/SettingsActivitySections.swift'), 'settings.activity.no_recent_logs.title'),
    ('contains', ('file', 'Sources/LorvexApple/Views/SettingsActivitySections.swift'), 'style: .inline'),
    ('count_eq', ('file', 'Sources/LorvexApple/Views/SettingsActivitySections.swift'), 'LorvexEmptyStatePanel(', 2),
    # --- macOSReopenPlaysItsFeedback ---
    ('contains', ('file', 'Sources/LorvexApple/Stores/AppStoreSelectedTaskActions.swift'), 'func reopenSelectedTask() async'),
    ('contains', ('file', 'Sources/LorvexApple/Stores/AppStoreSelectedTaskActions.swift'), 'let updatedToday = try await core.reopenTask(id: id)\n      feedbackProvider.playFeedback(.taskReopened)'),
    # --- pastItemsFadeTheirMarksNotTheirWords ---
    ('absent', ('dir', 'Sources/LorvexMobile', False), 'isPast ? 0.45'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), 'isPast ? 0.45'),
    ('absent', ('dir', 'Sources/LorvexApple/Views', False), 'isPast == true ? 0.45'),
    ('absent', ('file', 'Sources/LorvexMobile/MobileCalendarAgendaPanel.swift'), 'nowMinutes: nowMinutes) ? 0.45'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexTimelineRow.swift'), '.opacity(isPast ? LorvexDesign.Palette.pastMarkOpacity : 1)'),
    # --- timeColumnsKeepTheirWordsAtEveryTextSize ---
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexTextSizeLayout.swift'), 'public var stacksTimeColumn: Bool { self >= .xxLarge }'),
    ('absent', ('file', 'Sources/LorvexCore/Support/LorvexTimelineRow.swift'), 'isAccessibilitySize'),
    ('contains', ('file', 'Sources/LorvexCore/Support/LorvexTimelineRow.swift'), '@ScaledMetric(relativeTo: .subheadline) private var timeScale'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileCalendarDayColumn.swift'), '@ScaledMetric(relativeTo: .footnote) private var gutterScale'),
    ('contains', ('file', 'Sources/LorvexMobile/MobileCalendarDayView.swift'), '.dynamicTypeSize(...DynamicTypeSize.xxxLarge)'),
    # --- viewThatFitsCandidatesHoldNoForEach ---
    # SwiftUI evaluates a ViewThatFits candidate it has not chosen during
    # animation frames, possibly off the main thread, and a main-actor ForEach
    # content closure run there traps (the iPad Today screen crashed this way).
    # Candidates are built from static branches; a dynamic list takes a single
    # container, such as one scroll view inside a custom Layout, instead.
    ('form_controls', ('dir', 'Sources', True)),
    ('view_that_fits_no_foreach', ('dir', 'Sources', True)),
    # --- widgetButtonsAreDrawnByWidgetKit ---
    # WidgetKit draws only SwiftUI-rendered views. On macOS the borderless
    # button style is an AppKit control, so a widget shows its unsupported-view
    # placeholder (a yellow box with a red prohibition sign) in its place, and
    # the headless widget gallery, which renders through SwiftUI, never shows
    # it. Widget buttons use `.plain`.
    ('absent', ('dir', 'Sources/LorvexWidgetViews', True), '.buttonStyle(.borderless)'),
    ('absent', ('dir', 'Sources/LorvexWidgetViews', True), 'BorderlessButtonStyle'),
    ('absent', ('dir', 'Sources/LorvexWidgetExtension', True), '.buttonStyle(.borderless)'),
    ('absent', ('dir', 'Sources/LorvexWidgetExtension', True), 'BorderlessButtonStyle'),
    # --- widgetTextUsesWidgetType ---
    # The Home Screen and desktop widgets set their text in `WidgetType`'s
    # roles, which name a text style per platform: macOS text styles run
    # smaller than iOS's (caption, caption2, and footnote are all 10 points),
    # so a bare style that reads well on an iPhone widget leaves a Mac widget's
    # text small and its levels indistinct. Glyphs and numerals keep their own
    # sizes, and the Lock Screen families keep the system's accessory styles.
    *[
        ('absent', ('file', f'Sources/{path}'), fragment)
        for path in (
            'LorvexWidgetViews/LorvexWidgetSmallView.swift',
            'LorvexWidgetViews/LorvexWidgetSystemView.swift',
            'LorvexWidgetViews/LorvexWidgetTaskRowView.swift',
            'LorvexWidgetViews/LorvexWidgetStateBadge.swift',
            'LorvexWidgetViews/LorvexHabitsWidgetView.swift',
            'LorvexWidgetViews/LorvexProgressWidgetView.swift',
            'LorvexWidgetExtension/LorvexHabitsWidget.swift',
            'LorvexWidgetExtension/LorvexProgressWidget.swift',
        )
        for fragment in (
            '.font(.caption', '.font(.footnote', '.font(.subheadline', '.font(.callout',
            '.font(.body', '.font(.headline', '.font(.title3',
        )
    ],
]
