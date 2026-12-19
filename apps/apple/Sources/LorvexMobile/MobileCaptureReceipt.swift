import LorvexCore
import SwiftUI

/// A snapshot of exactly the tasks returned by a committed single or batch capture.
public struct MobileCaptureReceipt: Hashable, Identifiable, Sendable {
  struct Entry: Hashable, Identifiable, Sendable {
    let id: LorvexTask.ID
    let title: String
    let listName: String?
    let plannedDate: Date?
    let plannedTime: Range<Int>?
    let deadline: Date?

    init(_ task: LorvexTask, listName: String?) {
      id = task.id
      title = task.title
      self.listName = listName
      plannedDate = task.plannedDate
      plannedTime = task.plannedTime
      deadline = task.dueDate
    }

    /// Keep the saved civil dates. The list can stay open past midnight.
    func schedule(on day: String) -> String? {
      var parts: [String] = []
      let sharedDay = deadline == plannedDate
      if let plannedDate {
        let date = LorvexDayPhrase.phrase(for: plannedDate, logicalDay: day, position: sharedDay ? .inline : .leading)
        parts.append(sharedDay ? LorvexTaskRowPlan.plannedAndDueLabel(date) : date)
        if let plannedTime {
          parts.append(lorvexClockRangeLabel(startMinutes: plannedTime.lowerBound, endMinutes: plannedTime.upperBound))
        }
      }
      if let deadline, !sharedDay {
        parts.append(
          LorvexTaskRowPlan.dueLabel(LorvexDayPhrase.phrase(for: deadline, logicalDay: day, position: .inline)))
      }
      return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
  }

  public let id: LorvexTask.ID
  let entries: [Entry]
  let destinations: [String]

  init?(tasks: [LorvexTask], lists: [LorvexList]) {
    guard let first = tasks.first else { return nil }
    id = first.id
    let names = Dictionary(lists.map { ($0.id, $0.displayName) }, uniquingKeysWith: { a, _ in a })
    var seen: Set<LorvexList.ID> = []
    var destinations: [String] = []
    entries = tasks.map { task in
      let listID = task.listID ?? LorvexListNaming.inboxID
      let name = names[listID] ?? (listID == LorvexListNaming.inboxID ? LorvexListNaming.localizedInboxName : nil)
      if seen.insert(listID).inserted, let name { destinations.append(name) }
      return Entry(task, listName: name)
    }
    self.destinations = destinations
  }

  static var savedTasks: String {
    String(
      localized: "capture.receipt.tasks", defaultValue: "Saved tasks", table: "Localizable", bundle: MobileL10n.bundle)
  }

  static var open: String {
    String(localized: "capture.receipt.open", defaultValue: "Open", table: "Localizable", bundle: MobileL10n.bundle)
  }

  var title: String {
    if entries.count == 1 { return entries[0].title }
    return "\(Self.savedTasks) (\(entries.count.formatted()))"
  }

  func detail(on day: String) -> String? {
    guard entries.count == 1, let schedule = entries[0].schedule(on: day) else { return destinationLabel }
    return [schedule, destinationLabel].compactMap { $0 }.joined(separator: " · ")
  }

  private var destinationLabel: String? {
    guard !destinations.isEmpty else { return nil }
    if destinations.count > 2 {
      return "\(MobileDestination.lists.title) (\(destinations.count.formatted()))"
    }
    let names = destinations.formatted(.list(type: .and))
    return String(
      localized: "capture.receipt.saved_to", defaultValue: "Saved to \(names)", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
}

struct MobileCapturedTasksView: View {
  let receipt: MobileCaptureReceipt
  let store: MobileStore

  // Keep membership and order fixed, but reflect edits made after opening a row.
  private func current(_ saved: MobileCaptureReceipt.Entry) -> MobileCaptureReceipt.Entry {
    guard let task = store.resolveTask(saved.id) else { return saved }
    let id = task.listID ?? LorvexListNaming.inboxID
    let name =
      store.lists?.lists.first { $0.id == id }?.displayName
      ?? (id == LorvexListNaming.inboxID ? LorvexListNaming.localizedInboxName : nil)
    return .init(task, listName: name)
  }

  var body: some View {
    List(receipt.entries) { saved in
      let entry = current(saved)
      Button {
        store.openTaskRouteOnCurrentStack(entry.id)
      } label: {
        HStack(spacing: LorvexDesign.Spacing.m) {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            Text(userContent: entry.title)
              .font(LorvexDesign.Typography.primaryText)
            if let schedule = entry.schedule(on: store.logicalTodayString) {
              Text(verbatim: schedule)
                .font(LorvexDesign.Typography.secondaryText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let name = entry.listName {
              Label {
                Text(userContent: name)
              } icon: {
                Image(systemName: "list.bullet")
              }
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.forward")
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
    .navigationTitle(MobileCaptureReceipt.savedTasks)
    .accessibilityIdentifier("capture.receipt.tasks")
  }
}
