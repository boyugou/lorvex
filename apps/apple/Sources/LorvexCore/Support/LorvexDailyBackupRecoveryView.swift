#if os(macOS) || os(iOS)
  import SwiftUI

  /// The page that brings back what no list shows any more: tasks an assistant archived, as they
  /// were, and items only a daily backup still has, as copies.
  struct LorvexDailyBackupRecoveryView: View {
    private enum Selection {
      case archived(LorvexArchivedTask)
      case copy(LorvexRecoverableBackupItem)

      var title: String {
        switch self {
        case .archived(let task): task.title
        case .copy(let item): item.title
        }
      }
      var effects: String {
        switch self {
        case .archived: RecoveryCopy.archivedEffects
        case .copy(let item): RecoveryCopy.effects(of: item.kind)
        }
      }
      var action: String {
        switch self {
        case .archived: RecoveryCopy.restoreArchived
        case .copy: RecoveryCopy.restore
        }
      }
    }

    let backups: [LorvexDailyBackup]
    let service: any LorvexBackupItemRecovering
    let didRecover: @MainActor () -> Void
    let describeError: @MainActor (Error) async -> String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var selectedDay: String?
    @State private var archived: [LorvexArchivedTask] = []
    @State private var candidates: [LorvexRecoverableBackupItem] = []
    @State private var loaded = false
    @State private var loadError: String?
    @State private var selected: Selection?
    @State private var request: LorvexBackupItemRecoveryRequest?
    @State private var isRecovering = false
    @State private var handledIDs: Set<String> = []
    @State private var status: String?
    @State private var recoveryError: String?

    private var day: String? { selectedDay ?? backups.first?.day }

    var body: some View {
      surface
        .task(id: day) { await load() }
        .alert(
          RecoveryCopy.confirm,
          isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }
          ), presenting: selected
        ) { selection in
          Button(selection.action) {
            switch selection {
            case .archived(let task): restore(task)
            case .copy(let item): recover(item)
            }
          }
          Button(RecoveryCopy.cancel, role: .cancel) {}
        } message: { selection in
          Text(verbatim: "\(selection.title)\n\n\(selection.effects)")
        }
        .interactiveDismissDisabled(isRecovering)
    }

    #if os(macOS)
      /// The inset the system gives a list's rows, so the title and the button line up with them.
      private static let rowInset: CGFloat = 16
    #endif

    private var surface: some View {
      #if os(macOS)
        VStack(spacing: 0) {
          Text(RecoveryCopy.title)
            .font(LorvexDesign.Typography.screenTitle)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.rowInset)
            .padding(.vertical, LorvexDesign.Spacing.l)
          Divider()
          backupList
          Divider()
          doneButton
            .keyboardShortcut(.cancelAction)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, Self.rowInset)
            .padding(.vertical, LorvexDesign.Spacing.m)
        }
        .frame(minWidth: 480, minHeight: 350)
        .background(LorvexDesign.Palette.groupedBackground)
      #else
        NavigationStack {
          backupList
            .navigationTitle(RecoveryCopy.title)
            .toolbar {
              ToolbarItem(placement: .confirmationAction) { doneButton }
            }
        }
      #endif
    }

    private var doneButton: some View {
      Button(RecoveryCopy.done) { dismiss() }
        .disabled(isRecovering)
    }

    private var backupList: some View {
      List {
        if status != nil || recoveryError != nil || isRecovering { Section { result } }
        if !archived.isEmpty {
          Section {
            ForEach(archived) { task in
              row(
                task.title, detail: task.archivedAt.map(label(for:)), id: "archived.\(task.id)"
              ) { selected = .archived(task) }
            }
          } header: {
            Text(RecoveryCopy.archivedHeader)
          } footer: {
            Text(RecoveryCopy.archivedFooter)
              #if os(macOS)
                // A plain Mac list draws a footer like its bold headers.
                .font(LorvexDesign.Typography.tertiaryText)
                .fontWeight(.regular)
                .listRowSeparator(.hidden)
              #endif
          }
        }
        if !backups.isEmpty { backupPicker }
        if !loaded || loadError != nil || isEmpty { Section { backupState } }
        if loaded, loadError == nil {
          ForEach(LorvexRecoverableBackupItem.Kind.allCases, id: \.self) { kind in
            let items = visibleCandidates.filter { $0.kind == kind }
            if !items.isEmpty {
              Section(RecoveryCopy.header(of: kind)) {
                ForEach(items) { item in
                  row(
                    item.title, detail: item.day.map(label(for:)), id: "item.\(item.id)"
                  ) { selected = .copy(item) }
                }
              }
            }
          }
        }
      }
    }

    private var backupPicker: some View {
      Section {
        LabeledContent(RecoveryCopy.backup) {
          Menu {
            ForEach(backups) { backup in
              Button {
                guard day != backup.day else { return }
                selectedDay = backup.day
                status = nil
                recoveryError = nil
              } label: {
                if backup.day == day {
                  Label(label(for: backup.day), systemImage: "checkmark")
                } else {
                  Text(verbatim: label(for: backup.day))
                }
              }
            }
          } label: {
            Text(verbatim: day.map(label(for:)) ?? "")
          }
          .disabled(isRecovering)
          .accessibilityIdentifier("dailyBackups.recovery.date")
        }
      }
    }

    /// Nothing to bring back from the selected backup, or from anywhere when there is none.
    private var isEmpty: Bool { visibleCandidates.isEmpty && (!backups.isEmpty || archived.isEmpty) }

    /// What came of the last item that was brought back.
    @ViewBuilder private var result: some View {
      if let status {
        Label {
          Text(status)
        } icon: {
          Image(systemName: "checkmark.circle")
            .foregroundStyle(LorvexDesign.Palette.success)
        }
        .accessibilityIdentifier("dailyBackups.recovery.result")
      }
      if let recoveryError {
        Label {
          Text(recoveryError)
        } icon: {
          Image(systemName: "exclamationmark.triangle")
            .foregroundStyle(LorvexDesign.Palette.warning)
        }
        Button(RecoveryCopy.retry) { Task { await load() } }
      }
      if isRecovering { ProgressView() }
    }

    @ViewBuilder private var backupState: some View {
      if !loaded {
        ProgressView()
      } else if let loadError {
        Text(loadError).foregroundStyle(.secondary)
        Button(RecoveryCopy.retry) { Task { await load() } }
      } else if isEmpty {
        Text(RecoveryCopy.empty).foregroundStyle(.secondary)
          .accessibilityIdentifier("dailyBackups.recovery.empty")
      }
    }

    private func row(
      _ title: String, detail: String?, id: String, _ action: @escaping () -> Void
    ) -> some View {
      Button(action: action) {
        #if os(macOS)
          HStack(spacing: LorvexDesign.Spacing.s) {
            rowText(title, detail: detail)
            Spacer()
            Image(systemName: "chevron.forward")
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)
          }
          .contentShape(Rectangle())
        #else
          rowText(title, detail: detail)
        #endif
      }
      #if os(macOS)
        .buttonStyle(.plain)
      #endif
      .disabled(isRecovering)
      .accessibilityIdentifier("dailyBackups.recovery.\(id)")
    }

    private func rowText(_ title: String, detail: String?) -> some View {
      Label {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          // Named colors: a list row's button tints the hierarchical styles,
          // and a date in the lighter accent measures 2:1.
          Text(userContent: title).lineLimit(2)
            .foregroundStyle(Color.primary)
          if let detail {
            Text(verbatim: detail)
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(Color.secondary)
          }
        }
      } icon: {
        Image(systemName: "arrow.uturn.backward")
      }
    }

    private var visibleCandidates: [LorvexRecoverableBackupItem] {
      candidates.filter { !handledIDs.contains($0.id) }
    }

    private func label(for day: String) -> String {
      LorvexDailyBackupDay.label(day, .abbreviated, locale)
    }

    private func label(for date: Date) -> String {
      date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
    }

    private func load() async {
      if let tasks = try? await service.archivedTasks() { archived = tasks }
      guard let day else {
        loaded = true
        return
      }
      loaded = false
      loadError = nil
      recoveryError = nil
      do {
        let result = try await Task.detached { [service] in
          try await service.recoverableBackupItems(day: day)
        }.value
        guard !Task.isCancelled, day == self.day else { return }
        candidates = result
      } catch {
        guard !Task.isCancelled, day == self.day else { return }
        let message = await describeError(error)
        guard !Task.isCancelled, day == self.day else { return }
        loadError = message
      }
      loaded = true
    }

    private func restore(_ task: LorvexArchivedTask) {
      guard !isRecovering else { return }
      isRecovering = true
      status = nil
      recoveryError = nil
      Task {
        defer { isRecovering = false }
        do {
          _ = try await service.unarchiveTask(id: task.id)
          status = RecoveryCopy.archivedRestored
          didRecover()
        } catch {
          recoveryError = await describeError(error)
        }
        if let tasks = try? await service.archivedTasks() { archived = tasks }
      }
    }

    private func recover(_ item: LorvexRecoverableBackupItem) {
      guard !isRecovering else { return }
      let pending =
        request.flatMap { $0.matches(item) ? $0 : nil }
        ?? LorvexBackupItemRecoveryRequest(item: item)
      request = pending
      isRecovering = true
      status = nil
      recoveryError = nil
      Task {
        defer { isRecovering = false }
        do {
          let copied = try await Task.detached { [service] in
            try await service.recoverBackupItem(pending)
          }.value
          handledIDs.insert(item.id)
          request = nil
          status = copied ? RecoveryCopy.restored : RecoveryCopy.alreadyPresent
          if copied { didRecover() }
        } catch {
          recoveryError = await describeError(error)
        }
      }
    }
  }

  enum RecoveryCopy {
    static var title: String {
      String(
        localized: "settings.daily_backups.recovery.title", defaultValue: "Recover Deleted Items",
        bundle: CoreL10n.bundle)
    }

    static var backup: String {
      String(
        localized: "settings.daily_backups.recovery.backup", defaultValue: "Backup",
        bundle: CoreL10n.bundle)
    }

    static var empty: String {
      String(
        localized: "settings.daily_backups.recovery.empty",
        defaultValue: "No deleted items found in this backup.",
        bundle: CoreL10n.bundle)
    }

    static var confirm: String {
      String(
        localized: "settings.daily_backups.recovery.confirm", defaultValue: "Recover this item?",
        bundle: CoreL10n.bundle)
    }

    static var restore: String {
      String(
        localized: "settings.daily_backups.recovery.copy", defaultValue: "Recover a Copy",
        bundle: CoreL10n.bundle)
    }

    static func header(of kind: LorvexRecoverableBackupItem.Kind) -> String {
      switch kind {
      case .task:
        String(localized: "data_export.category.tasks", defaultValue: "Tasks", bundle: CoreL10n.bundle)
      case .habit:
        String(localized: "data_export.category.habits", defaultValue: "Habits", bundle: CoreL10n.bundle)
      case .event:
        String(
          localized: "data_export.category.calendar_events", defaultValue: "Calendar Events",
          bundle: CoreL10n.bundle)
      case .memory:
        String(localized: "data_export.category.memory", defaultValue: "Memory", bundle: CoreL10n.bundle)
      }
    }

    static func effects(of kind: LorvexRecoverableBackupItem.Kind) -> String {
      switch kind {
      case .task:
        String(
          localized: "settings.daily_backups.recovery.effects",
          defaultValue:
            "Lorvex adds a new open task with its notes and checklist. Set up any reminders, repeating schedules, or dependencies again.",
          bundle: CoreL10n.bundle)
      case .habit:
        String(
          localized: "settings.daily_backups.recovery.effects.habit",
          defaultValue: "Lorvex adds the habit again with its history and reminders.",
          bundle: CoreL10n.bundle)
      case .event:
        String(
          localized: "settings.daily_backups.recovery.effects.event",
          defaultValue:
            "Lorvex adds the event again. A repeating event keeps the days you changed or cancelled. Link its tasks again.",
          bundle: CoreL10n.bundle)
      case .memory:
        String(
          localized: "settings.daily_backups.recovery.effects.memory",
          defaultValue: "Lorvex adds the memory again with its text.",
          bundle: CoreL10n.bundle)
      }
    }

    static var restored: String {
      String(
        localized: "settings.daily_backups.recovery.restored", defaultValue: "Copy recovered.",
        bundle: CoreL10n.bundle)
    }

    static var alreadyPresent: String {
      String(
        localized: "settings.daily_backups.recovery.already_present",
        defaultValue: "This item is already in Lorvex.",
        bundle: CoreL10n.bundle)
    }

    static var archivedHeader: String {
      String(
        localized: "settings.recovery.archived.header", defaultValue: "Archived Tasks",
        bundle: CoreL10n.bundle)
    }

    static var archivedFooter: String {
      String(
        localized: "settings.recovery.archived.footer",
        defaultValue: "Archived tasks are not in any list. Nothing about them is lost.",
        bundle: CoreL10n.bundle)
    }

    static var archivedEffects: String {
      String(
        localized: "settings.recovery.archived.effects",
        defaultValue: "The task goes back to its list as it was.",
        bundle: CoreL10n.bundle)
    }

    static var restoreArchived: String {
      String(
        localized: "settings.recovery.archived.restore", defaultValue: "Restore",
        bundle: CoreL10n.bundle)
    }

    static var archivedRestored: String {
      String(
        localized: "settings.recovery.archived.restored", defaultValue: "Task restored.",
        bundle: CoreL10n.bundle)
    }

    static var retry: String {
      String(
        localized: "settings.daily_backups.recovery.retry", defaultValue: "Try Again",
        bundle: CoreL10n.bundle)
    }

    static var done: String {
      String(localized: "common.done", defaultValue: "Done", bundle: CoreL10n.bundle)
    }

    static var cancel: String {
      String(localized: "common.cancel", defaultValue: "Cancel", bundle: CoreL10n.bundle)
    }
  }
#endif
