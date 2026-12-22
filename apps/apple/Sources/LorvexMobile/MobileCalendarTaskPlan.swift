import LorvexCore
import SwiftUI

/// A task occupies one civil day, even when the default event would run
/// overnight. Keep the clock shown on the grid, including its end at midnight.
struct MobileCalendarTaskSlot: Equatable {
  let day: String
  var time: Range<Int>?

  init(_ timing: CalendarEventTiming) {
    day = timing.startDate
    guard let start = lorvexMinutesSinceMidnight(timing.startTime) else { return }
    let end = timing.daySpan > 0 ? 1440 : lorvexMinutesSinceMidnight(timing.endTime) ?? start + 30
    time = start..<min(1440, end > start ? end : start + 30)
  }

  func label(today: String) -> String {
    let date =
      PlannedDayBridge.storageDate(forLogicalDay: day).map {
        LorvexDayPhrase.phrase(for: $0, logicalDay: today, position: .leading)
      } ?? day
    guard let time else { return date }
    return date + " · " + MobileTodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound)
  }
}

extension MobileStore {
  /// Start with tasks already on this day without a time. Then browse
  /// undated work, following the database cursor even across filtered pages.
  struct CalendarTaskCursor: Equatable {
    var onDay = true
    var offset = 0
  }

  func calendarTaskChoices(
    for slot: MobileCalendarTaskSlot, text: String, cursor: CalendarTaskCursor,
    limit: Int = 40
  ) async throws -> (tasks: [LorvexTask], next: CalendarTaskCursor?) {
    var results: [LorvexTask] = []
    var seen = Set<String>()
    var page = cursor
    if slot.time == nil { page.onDay = false }
    while results.count < limit {
      try Task.checkCancellation()
      let query = TaskListQueryRequest(
        status: LorvexTask.Status.actionableFilter, text: text,
        plannedFrom: page.onDay ? slot.day : nil, plannedTo: page.onDay ? slot.day : nil,
        availability: "visible", plannedPresence: page.onDay ? nil : "absent",
        limit: limit - results.count, offset: page.offset)
      let batch = try await core.listTasks(query: query)
      results += batch.tasks.filter {
        $0.canPlanInCalendar(on: slot.day, timed: slot.time != nil) && seen.insert($0.id).inserted
      }
      if let next = batch.nextOffset, next > page.offset {
        page.offset = next
      } else if page.onDay {
        page = CalendarTaskCursor(onDay: false)
      } else {
        return (results, nil)
      }
    }
    return (results, page)
  }

  func saveCalendarPlan(
    _ task: LorvexTask, slot: MobileCalendarTaskSlot,
    onCommitted: @MainActor () -> Void = {}
  ) async -> Bool {
    var saved = false
    _ = await mutateTaskReturningToday(id: task.id) {
      guard let change = try await core.planCalendarTask(task, on: slot.day, time: slot.time) else {
        return await todayAfterCommittedMutation(source: "calendar.plan.stale")
      }
      saved = true
      offerPlanUndo([change], message: slot.label(today: logicalTodayString))
      feedbackProvider.playFeedback(.taskMoved)
      onCommitted()
      return await todayAfterCommittedMutation(source: "calendar.plan")
    }
    return saved
  }
}

/// Choosing a row previews the task and its block. Only Plan changes the task.
/// The event draft stays independent of any changes to this range.
struct MobileCalendarTaskPlan: View {
  let store: MobileStore
  let initial: MobileCalendarTaskSlot
  @Binding var slot: MobileCalendarTaskSlot
  @Binding var selected: LorvexTask?
  @Binding var notice: String?
  @State private var text = ""
  @State private var tasks: [LorvexTask] = []
  @State private var blocked = Set<String>()
  @State private var next: MobileStore.CalendarTaskCursor?
  @State private var loading = true
  @State private var failed = false
  @State private var request = 0
  @State private var loaded: Search?
  @FocusState private var searching: Bool

  private struct Search: Equatable {
    let text: String
    let revision: UInt64
    let request: Int
  }

  var body: some View {
    if let selected {
      Section {
        row(selected, checked: true)
          .accessibilityHint(MobileTodayPlanMenu.choose)
      }
      Section {
        if let day = PlannedDayBridge.displayDate(forLogicalDay: slot.day) {
          MobileTaskTimeRows(time: $slot.time, day: day, length: selected.estimatedMinutes)
        }
      } header: {
        slotLabel
      }
    } else {
      Section {
        if let notice {
          Label(notice, systemImage: "exclamationmark.circle")
            .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.warning))
        }
        HStack {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
          TextField(
            String(
              localized: "tasks.search.prompt", defaultValue: "Search tasks",
              table: "Localizable", bundle: MobileL10n.bundle), text: $text
          )
          .focused($searching)
          .submitLabel(.search)
          .accessibilityIdentifier("calendar.plan.search")
        }
        ForEach(tasks) { task in row(task, checked: false) }
        if loading {
          ProgressView().frame(maxWidth: .infinity)
        } else if failed {
          Button(
            String(
              localized: "common.try_again", defaultValue: "Try Again",
              table: "Localizable", bundle: MobileL10n.bundle)
          ) { request += 1 }
        } else if next != nil {
          Button(MobileTodayCalmCopy.briefingMore) { request += 1 }
        } else if tasks.isEmpty {
          if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            MobileEmptyState(
              icon: "checklist",
              title: String(
                localized: "today.list.none_left",
                defaultValue: "No tasks left", table: "Localizable", bundle: MobileL10n.bundle))
          } else {
            MobileEmptyState.search(text: text)
          }
        }
      } header: {
        slotLabel
      }
      .task(id: search) { await load(search) }
    }
  }

  private var slotLabel: some View {
    Label(slot.label(today: store.logicalTodayString), systemImage: "calendar")
      .textCase(nil)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.primary)
      .accessibilityIdentifier("calendar.plan.slot")
  }

  private func row(_ task: LorvexTask, checked: Bool) -> some View {
    Button {
      searching = false
      notice = nil
      selected = checked ? nil : task
      slot = initial
    } label: {
      HStack(spacing: LorvexDesign.Spacing.m) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Text(userContent: task.title).font(.body.weight(.medium)).foregroundStyle(.primary)
          if let detail = store.planningDetail(task, blocked: blocked, day: store.logicalTodayString) {
            Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 0)
        Image(systemName: checked ? "chevron.up.chevron.down" : "circle")
          .foregroundStyle(checked ? Color.accentColor : Color.secondary)
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!checked && loading)
    .accessibilityAddTraits(checked ? .isSelected : [])
    .accessibilityIdentifier(checked ? "calendar.plan.change" : "calendar.plan.task.\(task.id)")
  }

  private var search: Search {
    Search(text: text, revision: store.taskWorkspaceRevision, request: request)
  }

  private func load(_ query: Search) async {
    if loaded == query {
      loading = false
      failed = false
      return
    }
    let append = loaded?.text == query.text && loaded?.revision == query.revision && next != nil
    loading = true
    failed = false
    do {
      if !append && !query.text.isEmpty { try await Task.sleep(for: .milliseconds(150)) }
      let result = try await store.calendarTaskChoices(
        for: initial, text: query.text,
        cursor: append ? (next ?? .init()) : .init())
      let gates = await store.blockedTaskIDs(in: result.tasks)
      guard !Task.isCancelled, query == search else { return }
      let existing = append ? tasks : []
      let ids = Set(existing.map(\.id))
      tasks = existing + result.tasks.filter { !ids.contains($0.id) }
      next = result.next
      blocked = append ? blocked.union(gates) : gates
      loaded = query
      loading = false
    } catch {
      guard !Task.isCancelled else { return }
      if !append {
        tasks = []
        loaded = nil
        next = nil
      }
      failed = true
      loading = false
    }
  }
}
