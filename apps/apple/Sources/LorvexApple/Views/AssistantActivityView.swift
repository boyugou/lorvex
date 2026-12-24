import LorvexCore
import SwiftUI

/// Everything assistants did on this Mac, by day, newest first. It has a window of its own, so it can
/// stay beside the main window while an assistant works; the list follows each write.
///
/// A recorded edit of a task or an event opens in place with its values before and after and an undo.
/// A batch opens to the items it covered, and each of those to its own edit. A task an assistant
/// archived is in no list, so its row brings it back, and the row of one it completed or cancelled
/// reopens it. Several tasks it created can be archived together. The row of a deleted item leads to the daily backups.
struct AssistantActivityView: View {
  let store: AppStore
  /// Which entry the window comes up with opened, for a capture.
  var startsOpen: (AssistantActivity) -> Bool = { _ in false }
  private static let pageSize = 60

  @Environment(\.openWindow) private var openWindow
  @State private var days: [Day]?
  @State private var hasEarlier = false
  @State private var failed = false
  @State private var reading = Reading(limit: pageSize)
  @State private var openedID: AssistantActivity.ID?
  @State private var isSaving = false
  @State private var isRecovering = false

  private struct Reading: Equatable {
    var limit: Int
    var changes = 0
  }

  private struct Day: Identifiable {
    let id: String
    var entries: [AssistantActivity]
  }

  var body: some View {
    Group {
      if let days, !days.isEmpty {
        list(days)
      } else if failed || days != nil {
        LorvexEmptyStatePanel(
          title: failed ? AssistantEditCopy.unavailable : Self.emptyTitle,
          message: Self.emptyMessage, systemImage: LorvexWindowID.assistantActivity.systemImage,
          tint: .secondary
        ) {}
      } else {
        ProgressView()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .lorvexMinimumWindowSize(.assistantActivity)
    .navigationTitle(LorvexWindowID.assistantActivity.title)
    .sheet(isPresented: $isRecovering) {
      LorvexDeletedItemRecovery(
        core: store.core, didRecover: { Task { await store.refresh() } },
        describeError: {
          await store.userFacingBannerMessage(for: $0, source: "macos.ui.daily_backups_failed")
        })
    }
    .task(id: reading) { await load() }
    .task {
      for await _ in NotificationCenter.default.notifications(named: DatabaseChangeSignal.didChangeNotification)
        .map({ _ in () })
      {
        reading.changes += 1
      }
    }
  }

  private func list(_ days: [Day]) -> some View {
    LorvexScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(days) { day in
          Text(heading(day.id))
            .font(LorvexDesign.Typography.sectionHeader)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, day.id == days.first?.id ? 0 : LorvexDesign.Spacing.l)
            .padding(.bottom, LorvexDesign.Spacing.xs)
          ForEach(day.entries) { entry in
            if entry.id != day.entries.first?.id { Divider() }
            AssistantActivityRow(
              store: store, entry: entry, isOpen: openedID == entry.id, isSaving: $isSaving
            ) {
              lorvexAnimated(LorvexDesign.Motion.quick) { openedID = openedID == entry.id ? nil : entry.id }
            } show: { route in
              show(route)
            } restore: { items in
              save { await store.restoreArchivedTasks(items.map(\.id)) }
            } archive: { items in
              save { await store.archiveTasks(items.map(\.id)) }
            } recover: {
              isRecovering = true
            } changed: {
              reading.changes += 1
            }
          }
        }
        if hasEarlier {
          Button(
            String(
              localized: "assistant.activity.earlier", defaultValue: "Show Earlier Activity",
              table: "Localizable", bundle: LorvexL10n.bundle)
          ) { reading.limit += Self.pageSize }
          .padding(.top, LorvexDesign.Spacing.m)
          .accessibilityIdentifier("assistant.activity.earlier")
        }
      }
      .padding(LorvexDesign.Spacing.l)
    }
  }

  private func save(_ write: @escaping () async -> Void) {
    guard !isSaving else { return }
    isSaving = true
    Task {
      await write()
      isSaving = false
      reading.changes += 1
    }
  }

  private func load() async {
    // An assistant often writes several times in a row. One read covers them.
    if days != nil { try? await Task.sleep(for: .milliseconds(250)) }
    guard !Task.isCancelled else { return }
    do {
      let page = try await store.core.loadAssistantActivity(limit: reading.limit)
      guard !Task.isCancelled else { return }
      let zone = store.logicalTimeZone
      let calendar = LorvexDateFormatters.gregorianCalendar(timeZone: zone)
      var grouped: [Day] = []
      for entry in page.entries {
        let parts = calendar.dateComponents([.year, .month, .day], from: entry.date)
        let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        if grouped.last?.id == key {
          grouped[grouped.count - 1].entries.append(entry)
        } else {
          grouped.append(Day(id: key, entries: [entry]))
        }
      }
      if days == nil { openedID = page.entries.first(where: startsOpen)?.id }
      days = grouped
      hasEarlier = page.hasEarlier
      failed = false
    } catch {
      if !Task.isCancelled, days == nil { failed = true }
    }
  }

  private func heading(_ day: String) -> String {
    guard let date = LorvexDateFormatters.ymdUTC.date(from: day) else { return day }
    return LorvexDayPhrase.phrase(for: date, logicalDay: store.logicalTodayDateString, position: .leading)
  }

  private func show(_ route: LorvexDeepLinkRoute) {
    openWindow(.main)
    NSApp.activate()
    Task { await store.openDeepLinkRoute(route) }
  }

  private static var emptyTitle: String {
    String(
      localized: "assistant.activity.empty.title", defaultValue: "No assistant activity",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private static var emptyMessage: String {
    String(
      localized: "assistant.activity.empty.message",
      defaultValue: "What an assistant adds, changes or completes on this Mac appears here.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
