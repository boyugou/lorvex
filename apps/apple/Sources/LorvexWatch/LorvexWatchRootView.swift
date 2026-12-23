import Foundation
import LorvexCore
import SwiftUI
#if os(watchOS)
  import WatchKit
#endif

/// The pages the Digital Crown moves through, in order.
public enum LorvexWatchPage: String, Hashable, Sendable {
  case today, habits, capture
}

/// The root watch view: vertical pages on the Digital Crown. The first page is
/// Today's list, headed by the lead task and its ring while its saved time
/// runs; the next pages hold today's habits, then capture with sync status. A
/// plus button beside the clock adds a task from Today and from the habits.
public struct LorvexWatchRootView: View {
  @Environment(\.scenePhase) private var scenePhase
  @State var store: LorvexWatchStore
  @State private var page: LorvexWatchPage
  @State private var clockRevision = 0
  @State private var expiredUndoID: String?
  /// The title just added with the plus button, shown until it has been read.
  @State private var addedTitle: String?
  private struct DayWake: Equatable {
    let end: Date?
    let clockRevision: Int
  }
  private let opensActions: Bool
  private let actionsTaskID: LorvexTask.ID?

  /// `initialPage`, `opensActions`, and `actionsTaskID` are the headless
  /// capture path's way to land on a page or on a task's actions (the lead's
  /// unless `actionsTaskID` names another); the app opens on Today.
  public init(
    store: LorvexWatchStore, initialPage: LorvexWatchPage = .today, opensActions: Bool = false,
    actionsTaskID: LorvexTask.ID? = nil
  ) {
    self.store = store
    _page = State(initialValue: initialPage)
    self.opensActions = opensActions
    self.actionsTaskID = actionsTaskID
  }

  public var body: some View {
    let dayEnd = scenePhase == .active ? store.snapshotDayInterval?.end : nil
    return NavigationStack {
      content
        .safeAreaInset(edge: .bottom, spacing: 0) {
          VStack(spacing: LorvexDesign.Spacing.xs) {
            addedNote
            completionUndo
          }
        }
        #if os(watchOS)
          .toolbar {
            if store.hasLoaded, store.canWrite, page != .capture {
              ToolbarItem(placement: .topBarLeading) { addButton }
            }
          }
        #endif
        // Revalidate the materialized logical day every time the watch scene
        // becomes active. A long-lived view identity can otherwise retain
        // yesterday's task/habit state in memory even though the reader now
        // expires yesterday's on-disk snapshot.
        .task(id: scenePhase) {
          guard scenePhase == .active else { return }
          async let drain: Void = store.drainPendingCommands()
          await store.refreshTodayIfNeeded()
          await drain
        }
        .onChange(of: scenePhase) { _, phase in
          if phase == .background { Task { await store.sendHeldCompletions() } }
        }
        .task(id: DayWake(end: dayEnd, clockRevision: clockRevision)) {
          if let dayEnd { await store.refreshAtDayEnd(dayEnd) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lorvexWatchPhoneReachable)) { _ in
          guard scenePhase == .active else { return }
          Task { await store.refreshTodayIfNeeded(onReconnect: true) }
        }
        .onReceive(
          NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
            .receive(on: RunLoop.main)
        ) { _ in
          guard scenePhase == .active else { return }
          clockRevision &+= 1
          Task { await store.refreshTodayIfNeeded() }
        }
        .onChange(of: store.habits.isEmpty) { _, empty in
          if empty && page == .habits { page = .today }
        }
        .userActivity(
          LorvexActivityType.openTask,
          isActive: store.lead(at: Date()) != nil
        ) { activity in
          guard let task = store.lead(at: Date()) else { return }
          configureOpenTaskActivity(activity, taskID: task.id, title: task.title)
        }
    }
  }

  #if os(watchOS)
    /// Opens the system's text input and adds what the person enters there. A
    /// title that could not be saved waits on the capture page; the button then
    /// leads to it, so a second title does not take its place.
    @ViewBuilder
    private var addButton: some View {
      let label = Label(
        String(
          localized: "watch.capture.placeholder", defaultValue: "New task",
          table: "Localizable", bundle: WatchL10n.bundle), systemImage: "plus"
      )
      .labelStyle(.iconOnly)
      Group {
        if store.captureTitle.isEmpty {
          TextFieldLink {
            label
          } onSubmit: { title in
            Task { await add(title) }
          }
        } else {
          Button {
            page = .capture
          } label: {
            label
          }
        }
      }
      .accessibilityIdentifier("watch.add")
    }

    private func add(_ title: String) async {
      let saved = await store.addTask(titled: title)
      WKInterfaceDevice.current().play(saved ? .success : .failure)
      if saved { addedTitle = title }
    }
  #endif

  /// What the plus button just added: dictation can mishear, and the new task
  /// is in the inbox rather than on the page in view.
  @ViewBuilder
  private var addedNote: some View {
    if let addedTitle {
      Label {
        Text(userContent: addedTitle).lineLimit(2)
      } icon: {
        Image(systemName: "checkmark")
      }
      .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
      .foregroundStyle(.white)
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .background(LorvexDesign.Palette.doneFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
      .transition(.opacity)
      .accessibilityIdentifier("watch.add.added")
      .task(id: addedTitle) {
        AccessibilityNotification.Announcement(addedTitle).post()
        guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
        lorvexAnimated(LorvexDesign.Motion.quick) { self.addedTitle = nil }
      }
    }
  }

  @ViewBuilder
  private var completionUndo: some View {
    if let offer = store.deliveryStatus.pendingCommands.last,
      let deadline = offer.undoUntil, deadline > store.now(), expiredUndoID != offer.id
    {
      Button {
        Task { await store.undoCompletion(id: offer.id) }
      } label: {
        Label {
          Text(
            String(
              localized: "watch.completion.undo", defaultValue: "Undo", table: "Localizable",
              bundle: WatchL10n.bundle))
        } icon: {
          Image(systemName: "arrow.uturn.backward")
        }
        .frame(minWidth: 88, minHeight: 44)
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .background(LorvexDesign.Palette.accent, in: Capsule())
      .foregroundStyle(.black)
      .padding(.bottom, LorvexDesign.Spacing.xs)
      .disabled(store.isLoading)
      .accessibilityValue(Text(verbatim: store.subject(of: offer.mutation) ?? ""))
      .accessibilityIdentifier("watch.completion.undo")
      .task(id: offer.id) {
        do {
          try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSince(store.now()))))
          expiredUndoID = offer.id
        } catch {
          // A new offer replaced this one, or it was taken back.
        }
      }
    }
  }

  /// The pages the Digital Crown moves through: Today, habits, then capture
  /// and sync status. The habits page is left out when there are none.
  @ViewBuilder
  private var content: some View {
    // Only before the first refresh has finished. `isLoading` is also true
    // while an action is journaled; a spinner then would rebuild the pages
    // under the finger on a day with no tasks left.
    if !store.hasLoaded {
      ProgressView()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      TabView(selection: $page) {
        LorvexWatchTodayPage(store: store, opensActions: opensActions, actionsTaskID: actionsTaskID)
          .tag(LorvexWatchPage.today)
        if !store.habits.isEmpty {
          LorvexWatchHabitsPage(store: store)
            .tag(LorvexWatchPage.habits)
        }
        List {
          LorvexWatchCaptureSection(store: store)
          LorvexWatchDeliveryStatusSection(store: store)
          Section { replicaStatus }
        }
        .navigationTitle(LorvexWatchCalmCopy.captureTitle)
        .tag(LorvexWatchPage.capture)
      }
      #if os(watchOS)
        .tabViewStyle(.verticalPage)
      #endif
    }
  }

  @ViewBuilder
  private var replicaStatus: some View {
    if store.canRequestReplica {
      Button {
        Task { await store.requestReplicaAndRefresh() }
      } label: {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Label(
            String(
              localized: "watch.status.refresh", defaultValue: "Refresh",
              table: "Localizable", bundle: WatchL10n.bundle), systemImage: "arrow.clockwise")
          Text(store.snapshotStatusText)
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
      }
      .disabled(store.isRequestingReplica)
      .accessibilityValue(store.snapshotStatusText)
      .accessibilityIdentifier("watch.status.refresh")
    } else {
      Text(store.snapshotStatusText)
        .font(LorvexDesign.Typography.tertiaryText)
        .foregroundStyle(.secondary)
        .listRowBackground(Color.clear)
        .accessibilityLabel(
          String(
            localized: "watch.status.a11y", defaultValue: "Watch data status",
            table: "Localizable", bundle: WatchL10n.bundle)
        )
        .accessibilityValue(store.snapshotStatusText)
    }
  }

}
