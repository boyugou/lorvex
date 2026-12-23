import LorvexCore
import SwiftUI

/// Everything assistants did on this Mac, by day, newest first. It has a window of its own, so it can
/// stay beside the main window while an assistant works; the list follows each write.
///
/// A recorded edit of a task opens in place with its values before and after and an undo. A batch
/// opens to the items it covered. A task an assistant archived is in no list, so its row brings it
/// back.
struct AssistantActivityView: View {
  let store: AppStore
  private static let pageSize = 60

  @Environment(\.openWindow) private var openWindow
  @State private var days: [Day]?
  @State private var hasEarlier = false
  @State private var failed = false
  @State private var reading = Reading(limit: pageSize)
  @State private var openedID: AssistantActivity.ID?
  @State private var isSaving = false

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
              entry: entry, logicalDay: store.logicalTodayDateString, timeZone: store.logicalTimeZone,
              isOpen: openedID == entry.id
            ) {
              lorvexAnimated(LorvexDesign.Motion.quick) { openedID = openedID == entry.id ? nil : entry.id }
            } show: { route in
              show(route)
            } restore: { item in
              Task {
                await store.restoreArchivedTask(item.id)
                reading.changes += 1
              }
            } review: {
              AssistantEditReview(store: store, entryID: entry.id, isSaving: $isSaving)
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

/// One write: which items, what happened, and when. A row that opens is a button with a chevron; the
/// others have a button that shows the item in the main window.
private struct AssistantActivityRow<Review: View>: View {
  let entry: AssistantActivity
  let logicalDay: String
  let timeZone: TimeZone
  let isOpen: Bool
  let toggle: () -> Void
  let show: (LorvexDeepLinkRoute) -> Void
  let restore: (AssistantActivity.Item) -> Void
  @ViewBuilder let review: () -> Review

  private static var trailingWidth: CGFloat { 28 }

  private var opens: Bool { entry.isReviewable || entry.items.count > 1 }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if opens {
        Button(action: toggle) {
          HStack(spacing: LorvexDesign.Spacing.s) {
            summary
            Image(systemName: isOpen ? "chevron.down" : "chevron.forward")
              .imageScale(.small).foregroundStyle(.secondary)
              .frame(width: Self.trailingWidth).accessibilityHidden(true)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityHint(
          Text(
            String(
              localized: "settings.advanced.a11y_hint", defaultValue: "Shows or hides more detail.",
              table: "Localizable", bundle: LorvexL10n.bundle))
        )
        .accessibilityIdentifier("assistant.activity.disclosure")
      } else {
        HStack(spacing: LorvexDesign.Spacing.s) {
          summary.accessibilityElement(children: .combine)
          if let item = entry.items.first, item.isArchived || entry.route(to: item) != nil {
            itemButton(item)
          } else {
            Color.clear.frame(width: Self.trailingWidth, height: 1)
          }
        }
      }
      if isOpen { details.padding(.leading, LorvexDesign.Spacing.xl) }
    }
    .padding(.vertical, LorvexDesign.Spacing.s)
  }

  private var summary: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Image(systemName: entry.subject.systemImage)
        .foregroundStyle(.secondary)
        .frame(width: LorvexDesign.Spacing.l)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(userContent: entry.title)
          .font(LorvexDesign.Typography.primaryText)
          .lineLimit(isOpen ? nil : 2)
        LorvexFactsLine(entry.facts(logicalDay: logicalDay))
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      Text(LorvexDateFormatters.clockTime(entry.date, timeZone: timeZone))
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .fixedSize()
    }
  }

  @ViewBuilder private var details: some View {
    if entry.isReviewable {
      review()
      if let item = entry.items.first {
        if item.isArchived {
          Button(Self.restoreLabel) { restore(item) }
        } else if let route = entry.route(to: item) {
          Button(Self.showLabel) { show(route) }
        }
      }
    } else {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(entry.items) { item in
          HStack(spacing: LorvexDesign.Spacing.s) {
            Text(userContent: item.name ?? AssistantEditCopy.unavailable)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(item.name == nil ? .secondary : .primary)
              .frame(maxWidth: .infinity, alignment: .leading)
            itemButton(item)
          }
          .frame(minHeight: Self.trailingWidth)
        }
      }
    }
  }

  @ViewBuilder private func itemButton(_ item: AssistantActivity.Item) -> some View {
    if item.isArchived {
      LorvexIconButton(
        systemImage: "arrow.uturn.backward", label: Self.restoreLabel,
        accessibilityIdentifier: "assistant.activity.restore"
      ) { restore(item) }
    } else if let route = entry.route(to: item) {
      LorvexIconButton(
        systemImage: "arrow.up.forward.app", label: Self.showLabel,
        accessibilityIdentifier: "assistant.activity.show"
      ) { show(route) }
    }
  }

  private static var restoreLabel: String {
    String(
      localized: "habits.row.restore", defaultValue: "Restore", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private static var showLabel: String {
    String(
      localized: "sticky.open_in_app", defaultValue: "Open in Lorvex", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
}
