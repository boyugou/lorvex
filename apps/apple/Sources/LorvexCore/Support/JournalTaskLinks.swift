import SwiftUI

/// One history read for the visible period. A day and a week resolve the
/// same dated excerpt, including after the app restarts or another device edits it.
struct JournalTaskLinks {
  struct Read: Equatable {
    let days: [String]
    let revision: UInt64?
    let reload: Int
    let enabled: Bool
  }

  var selected: ReviewBlocker?
  var tasks: [JournalFollowUpTask] = []
  var loaded: Read?
  var failed: Read?
  var reload = 0

  func read(entries: [DailyReviewEntry], followUp: LorvexWeekReviewPage.FollowUp?) -> Read {
    Read(
      days: entries.filter { $0.blockers.trimmedNilIfEmpty != nil }.map(\.date),
      revision: followUp?.history?.revision, reload: reload, enabled: followUp != nil)
  }

  func linked(to blockers: [ReviewBlocker]) -> [JournalFollowUpTask] {
    tasks.filter { task in
      blockers.contains { $0.day == task.sourceDay && $0.text == task.excerpt }
    }
  }

  func remaining(_ blockers: [ReviewBlocker], for request: Read) -> [ReviewBlocker] {
    guard request.enabled, request.revision == nil || loaded == request else { return [] }
    var seen = Set<String>()
    return blockers.filter { seen.insert($0.text).inserted && linked(to: [$0]).isEmpty }
  }

  mutating func record(_ task: LorvexTask, for blocker: ReviewBlocker) {
    if !tasks.contains(where: { $0.id == task.id }) {
      tasks.append(
        JournalFollowUpTask(
          id: task.id, title: task.title,
          plannedDay: task.plannedDate.map(LorvexDateFormatters.ymdUTC.string(from:)),
          status: task.status, sourceDay: blocker.day, excerpt: blocker.text))
    }
    reload += 1
  }
}

#if os(macOS) || os(iOS)
  struct JournalTaskPresenter: ViewModifier {
    @Binding var links: JournalTaskLinks
    let read: JournalTaskLinks.Read
    let followUp: LorvexWeekReviewPage.FollowUp?
    let dayLabel: (String) -> String
    let defaultDate: (String) -> Date?

    func body(content: Content) -> some View {
      content
        .task(id: read) {
          guard let history = followUp?.history, !read.days.isEmpty else { return }
          do {
            let tasks = try await history.core.loadJournalFollowUpTasks(days: read.days)
            guard !Task.isCancelled, read.reload == links.reload else { return }
            links.tasks = tasks
            links.loaded = read
            links.failed = nil
          } catch {
            guard !Task.isCancelled, read.reload == links.reload else { return }
            links.failed = read
            links.loaded = nil
            await history.onError(error)
          }
        }
        .sheet(item: $links.selected) { blocker in
          if let followUp, let date = defaultDate(followUp.logicalToday) {
            ReviewFollowUpSheet(
              blocker: blocker, dayLabel: dayLabel(blocker.day),
              create: followUp.create, didCreate: { links.record($0, for: blocker) },
              logicalToday: followUp.logicalToday, plannedDate: date)
          }
        }
    }
  }

  /// Attach only to saved writing. A long reflection never needs one button
  /// per line. The menu offers just the excerpts that still need a task.
  public struct DailyJournalActions: View {
    let entry: DailyReviewEntry
    let followUp: LorvexWeekReviewPage.FollowUp
    let dayLabel: (String) -> String
    let openTask: (String) -> Void
    @State private var links = JournalTaskLinks()

    public init(
      entry: DailyReviewEntry, followUp: LorvexWeekReviewPage.FollowUp,
      dayLabel: @escaping (String) -> String, openTask: @escaping (String) -> Void
    ) {
      self.entry = entry
      self.followUp = followUp
      self.dayLabel = dayLabel
      self.openTask = openTask
    }

    public var body: some View {
      let blockers = ReviewBlocker.entries(in: entry)
      if !blockers.isEmpty {
        let read = links.read(entries: [entry], followUp: followUp)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          JournalTaskRetry(links: $links, read: read)
          JournalTaskActions(links: $links, read: read, blockers: blockers, dayLabel: dayLabel, openTask: openTask)
        }
        .font(.subheadline.weight(.medium))
        .buttonStyle(.borderless)
        .modifier(
          JournalTaskPresenter(
            links: $links, read: read, followUp: followUp,
            dayLabel: dayLabel, defaultDate: ReviewBlocker.tomorrow))
      }
    }
  }
#endif

struct JournalTaskRetry: View {
  @Binding var links: JournalTaskLinks
  let read: JournalTaskLinks.Read

  var body: some View {
    if links.failed == read {
      Button {
        links.reload += 1
      } label: {
        Label(
          String(
            localized: "review.week.reload_tasks", defaultValue: "Reload Linked Tasks",
            bundle: CoreL10n.bundle), systemImage: "arrow.clockwise")
      }
      .accessibilityIdentifier("review.followup.retry")
    }
  }
}

struct JournalTaskActions: View {
  @Binding var links: JournalTaskLinks
  let read: JournalTaskLinks.Read
  let blockers: [ReviewBlocker]
  let dayLabel: (String) -> String
  let openTask: (String) -> Void

  var body: some View {
    ForEach(links.linked(to: blockers)) { task in
      Button {
        openTask(task.id)
      } label: {
        Label {
          Text(userContent: [task.title, task.plannedDay.map(dayLabel)].compactMap { $0 }.joined(separator: " · "))
            .multilineTextAlignment(.leading)
        } icon: {
          Image(systemName: task.status == .completed ? task.status.statusSymbolName : "arrow.up.forward.square")
        }
        .frame(minHeight: minimumHeight)
        .contentShape(Rectangle())
      }
      .accessibilityValue(task.status.localizedName)
      .accessibilityHint(WeekJournalCopy.openTask)
      .accessibilityIdentifier("review.followup.receipt")
    }
    let remaining = links.remaining(blockers, for: read)
    #if os(macOS) || os(iOS)
      if remaining.count > 1 {
        Menu {
          ForEach(remaining) { blocker in
            Button {
              links.selected = blocker
            } label: {
              Text(userContent: blocker.text)
            }
          }
        } label: {
          planLabel
        }
        .accessibilityIdentifier("review.followup.choose")
      }
    #endif
    if remaining.count == 1, let blocker = remaining.first {
      Button {
        links.selected = blocker
      } label: {
        planLabel
      }
      .accessibilityValue(blocker.text)
      .accessibilityIdentifier("review.followup.plan.\(blocker.day).\(blocker.index)")
    }
  }

  private var minimumHeight: CGFloat {
    #if os(iOS)
      44
    #else
      24
    #endif
  }

  private var planLabel: some View {
    Label(WeekJournalCopy.plan, systemImage: "calendar.badge.plus")
      .frame(minHeight: minimumHeight)
      .contentShape(Rectangle())
  }
}
