import AppKit
import LorvexCore
import SwiftUI

struct LorvexAppCommands: Commands {
  @Environment(\.openWindow) private var openWindow
  @FocusedValue(\.lorvexTaskCommandContext) private var taskCommandContext

  @FocusedValue(\.focusWindowQuickAdd) private var focusWindowQuickAdd
  @FocusedValue(\.findInDetachedReview) private var findInDetachedReview

  let store: AppStore

  var body: some Commands {
    // Custom About panel populated from AppMetadata, replacing the bare default.
    CommandGroup(replacing: .appInfo) {
      Button(
        String(
          format: String(
            localized:
              "app.commands.about",
            defaultValue: "About %@",
            table: "Localizable",
            bundle: LorvexL10n.bundle
          ),
          AppMetadata.appDisplayName
        )
      ) {
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
          .applicationName: AppMetadata.appDisplayName,
          .applicationVersion: AppMetadata.displayVersion,
          .init(rawValue: "Copyright"): "Apache-2.0 licensed.",
        ])
      }
    }

    // A real Help menu — no email; Help routes to the lorvex.app website and
    // support pages.
    CommandGroup(replacing: .help) {
      if let websiteURL {
        Link(
          String(
            format: String(
              localized:
                "app.commands.website",
              defaultValue: "%@ Website",
              table: "Localizable",
              bundle: LorvexL10n.bundle
            ),
            AppMetadata.appDisplayName
          ),
          destination: websiteURL
        )
      }
      if let supportURL {
        Link(
          String(
            format: String(
              localized:
                "app.commands.support",
              defaultValue: "%@ Support",
              table: "Localizable",
              bundle: LorvexL10n.bundle
            ),
            AppMetadata.appDisplayName
          ),
          destination: supportURL
        )
      }
    }

    // The standard File-menu "Export" area: save the calendar timeline window
    // as an `.ics` file. macOS otherwise had no entry point for the built
    // `exportCalendarICS` action (iOS, MCP, and the App Intent do).
    CommandGroup(after: .importExport) {
      Button(
        String(
          localized: "calendar.export_ics.action", defaultValue: "Export Calendar…",
          table: "Localizable",
          bundle: LorvexL10n.bundle)
      ) {
        Task { await store.exportCalendarICSToFile() }
      }
    }

    // Give the sidebar the standard macOS toggle affordances — a View-menu item
    // and ⌃⌘S — instead of only the bare toolbar button. The Calendar's own
    // view commands follow it while a window shows the Calendar.
    CommandGroup(replacing: .sidebar) {
      SidebarVisibilityCommandButton()
      CalendarViewCommands()
    }

    // Find in the Edit menu, where macOS users look for it. The app adds no
    // text-editing command set, so this group is otherwise empty.
    CommandGroup(replacing: .textEditing) {
      Button(
        String(localized: "app.commands.find", defaultValue: "Find…", table: "Localizable", bundle: LorvexL10n.bundle)
      ) {
        if let findInDetachedReview {
          findInDetachedReview()
        } else {
          openWindow(.main)
          store.beginSearch()
        }
      }
      .keyboardShortcut("f", modifiers: [.command])
    }

    CommandGroup(after: .newItem) {
      Button(AppCommand.newTask.title) {
        if let focusWindowQuickAdd {
          focusWindowQuickAdd()
        } else {
          openWindow(.main)
          AppCommand.newTask.perform(in: store)
        }
      }
      .keyboardShortcut(AppCommand.newTask.keyboardShortcut)

      Button(AppCommand.quickCapture.title) {
        AppCommand.quickCapture.perform(in: store)
      }
      .keyboardShortcut(AppCommand.quickCapture.keyboardShortcut)

      Button(
        String(
          localized: "app.commands.command_palette", defaultValue: "Command Palette", table: "Localizable",
          bundle: LorvexL10n.bundle)
      ) {
        store.showCommandPalette.toggle()
        // Only surface the main window when opening the palette; toggling it off
        // must not yank focus back from whatever window the user is in.
        if store.showCommandPalette {
          openWindow(.main)
        }
      }
      .keyboardShortcut("k", modifiers: [.command])

    }

    CommandMenu(AppCommandMenu.workspace.title) {
      ForEach(LorvexWindowID.workspaceWindows, id: \.self) { windowID in
        workspaceWindowButton(windowID)
      }
      Divider()
      Button(LorvexWindowID.assistantActivity.title) { openWindow(.assistantActivity) }
    }

    // The numbered sidebar destinations in sidebar order, then the Lists
    // catalog, which has no row and no number, set apart below them.
    CommandMenu(AppCommandMenu.navigate.title) {
      ForEach(SidebarSelection.mainNavigationItems.filter { $0.navigationShortcut != nil }) {
        selection in
        navigationButton(selection)
      }
      Divider()
      ForEach(SidebarSelection.mainNavigationItems.filter { $0.navigationShortcut == nil }) {
        selection in
        navigationButton(selection)
      }
    }

    CommandMenu(AppCommandMenu.task.title) {
      Button(AppCommand.refresh.title) {
        AppCommand.refresh.perform(in: store)
      }
      .keyboardShortcut(AppCommand.refresh.keyboardShortcut)

      Divider()

      ForEach(TaskCommand.allCases, id: \.self) { command in
        taskCommandButton(command)
      }

      Divider()

      // The key window's undo manager is the one the Edit menu's Undo item acts on.
      Menu(AppStore.planTaskTitle) {
        ForEach(TaskPlanDayChoice.allCases) { choice in
          Button(choice.title) {
            guard let taskCommandContext else { return }
            let undoManager = NSApp.keyWindow?.undoManager
            Task {
              await taskCommandContext.planSelection(
                daysFromToday: choice.daysFromToday, undoManager: undoManager)
            }
          }
        }
      }
      .disabled(!(taskCommandContext?.canPlanSelection ?? false))
    }
  }

  private var websiteURL: URL? {
    URL(string: LorvexWebLinks.websiteURL)
  }

  private var supportURL: URL? {
    URL(string: LorvexWebLinks.supportURL)
  }

  private func openMainWorkspace(_ selection: SidebarSelection) {
    store.navigateToWorkspace(selection)
    openWindow(.main)
  }

  @ViewBuilder
  private func navigationButton(_ selection: SidebarSelection) -> some View {
    let button = Button(String(localized: selection.macOSLocalizedTitle)) {
      openMainWorkspace(selection)
    }

    if let shortcut = selection.navigationShortcut {
      button.keyboardShortcut(shortcut, modifiers: [.command])
    } else {
      button
    }
  }

  @ViewBuilder
  private func workspaceWindowButton(_ windowID: LorvexWindowID) -> some View {
    let button = Button(windowID.windowMenuTitle) {
      openWindow(windowID)
    }

    if let shortcut = windowID.keyboardShortcut {
      button.keyboardShortcut(shortcut, modifiers: LorvexWindowID.keyboardShortcutModifiers)
    } else {
      button
    }
  }

  private func taskCommandButton(_ command: TaskCommand) -> some View {
    Button(command.title(isStarted: taskCommandContext?.singleTaskIsStarted ?? false)) {
      guard let taskCommandContext else { return }
      // ⌘⌫ reaches the menu before the focused text, which uses it to delete to
      // the beginning of the line.
      if command == .cancel, LorvexTextEditingShortcut.yieldCommandDelete() { return }
      command.perform(in: taskCommandContext) { taskID in
        openTaskDetail(taskID)
      }
    }
    .keyboardShortcut(command.keyboardShortcut)
    .disabled(!command.isEnabled(in: taskCommandContext))
  }

  private func openTaskDetail(_ taskID: LorvexTask.ID) {
    store.selectedTaskID = taskID
    openWindow(.taskDetail)
    Task { await store.loadSelectedTaskDetail() }
  }
}
