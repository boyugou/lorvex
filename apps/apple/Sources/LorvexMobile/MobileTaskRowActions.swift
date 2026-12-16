import LorvexCore
import SwiftUI

/// What a task row can do on iPhone and iPad: complete the task, start or
/// pause it, move it to a later day, file it into another list, and hand it
/// to the assistant or take it back. Hosts build it with
/// ``MobileStore/rowActions(for:afterSuccess:)``, so every row surface offers
/// the same actions.
struct MobileTaskRowActions {
  var complete: () async -> Void
  /// Returns a finished or cancelled task to the open list.
  var reopen: () async -> Void
  var start: () async -> Void
  var pause: () async -> Void
  /// Moves the task to the day `days` days after today.
  var deferByDays: (Int) async -> Void
  /// The lists a task can be filed into, in catalog order.
  var lists: [LorvexList]
  /// Files the task into the list with the given id.
  var moveToList: (LorvexList.ID) async -> Void
  /// Carry the task shown when the menu opened through to the write.
  var delegate: (LorvexTaskDelegationAction, LorvexTask) async -> Void
}

/// The days a task can be deferred by from a row's context menu or the task
/// detail: tomorrow, in three days, or next week, the choices the macOS defer
/// menu offers.
enum MobileDeferChoice: Int, CaseIterable, Identifiable {
  case tomorrow = 1
  case inThreeDays = 3
  case nextWeek = 7

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .tomorrow:
      String(
        localized: "date_chip.tomorrow", defaultValue: "Tomorrow", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .inThreeDays:
      String(
        localized: "task.defer.in_3_days", defaultValue: "In 3 days", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .nextWeek:
      String(
        localized: "date_chip.next_week", defaultValue: "Next Week", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }

  var systemImage: String {
    switch self {
    case .tomorrow: "sun.max"
    case .inThreeDays: "calendar"
    case .nextWeek: "calendar.badge.clock"
    }
  }
}

/// A Defer menu listing the ``MobileDeferChoice`` days.
struct MobileDeferMenu<MenuLabel: View>: View {
  let deferByDays: (Int) async -> Void
  @ViewBuilder var label: () -> MenuLabel

  var body: some View {
    Menu {
      ForEach(MobileDeferChoice.allCases) { choice in
        Button {
          Task { await deferByDays(choice.rawValue) }
        } label: {
          Label(choice.title, systemImage: choice.systemImage)
        }
      }
    } label: {
      label()
    }
  }
}

/// The words the row actions and the task detail share.
enum MobileTaskActionCopy {
  static var start: String {
    String(
      localized: "action.start", defaultValue: "Start", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var pause: String {
    String(
      localized: "task.action.pause", defaultValue: "Pause", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var complete: String {
    String(
      localized: "action.complete", defaultValue: "Complete", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var reopen: String {
    String(
      localized: "action.reopen", defaultValue: "Reopen", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  /// What a task's completion circle does: Complete for an open task, Reopen
  /// for a done one.
  static func completionToggle(isDone: Bool) -> String {
    isDone ? reopen : complete
  }

  static var deferTask: String {
    String(
      localized: "action.defer", defaultValue: "Defer", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var moveToList: String {
    String(
      localized: "task.action.move_to_list", defaultValue: "Move to List", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  /// The title of a hand-off action.
  static func delegationAction(_ action: LorvexTaskDelegationAction) -> String {
    switch action {
    case .handToAssistant:
      String(
        localized: "task.action.hand_to_assistant", defaultValue: "Hand to Assistant",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .markRead: LorvexTaskDelegationAction.markReadTitle
    case .takeBack:
      String(
        localized: "task.action.take_back", defaultValue: "Take Back", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }
}

/// The shared row actions (``MobileTaskRowActions``): Start or Pause on the
/// leading swipe; Complete (the full swipe) and Defer to tomorrow on the
/// trailing swipe; and a context menu with Complete, Start or Pause, a Defer
/// menu of days, handoff actions while the task is open work
/// (``LorvexTaskDelegationAction/available(for:)``), and a Move to List menu.
/// A finished or cancelled task has nothing to complete,
/// start, or defer, so its trailing swipe (the full swipe) and its context menu
/// offer Reopen alone. Used by the plain action row and the batch-selectable
/// workspace row; the latter passes `isBatchSelecting: true` to suppress the
/// actions while selecting. An open task held up by an unfinished one
/// (`isHeldUp`) offers no Start, since the core would refuse it; its row's
/// blocked capsule says why.
private struct MobileTaskRowActionsModifier: ViewModifier {
  let task: LorvexTask
  let actions: MobileTaskRowActions
  let isMutating: Bool
  let isBatchSelecting: Bool
  let isHeldUp: Bool

  private var isResolved: Bool { task.status.isResolved }

  func body(content: Content) -> some View {
    content
      .swipeActions(edge: .leading, allowsFullSwipe: true) {
        if MobileTaskWorkShortcut.resolve(status: task.status, handoff: LorvexTaskDelegationMarker(task: task)) != nil {
          startOrPauseButton
            .tint(LorvexDesign.Palette.accent)
            .disabled(isMutating || isBatchSelecting)
        }
      }
      .swipeActions(edge: .trailing, allowsFullSwipe: true) {
        if isResolved {
          reopenButton
            .tint(LorvexDesign.Palette.accent)
            .disabled(isMutating || isBatchSelecting)
        } else {
          Button {
            Task { await actions.complete() }
          } label: {
            Label(MobileTaskActionCopy.complete, systemImage: "checkmark.circle")
          }
          .tint(LorvexDesign.Palette.done)
          .disabled(isMutating || isBatchSelecting)

          Button {
            Task { await actions.deferByDays(MobileDeferChoice.tomorrow.rawValue) }
          } label: {
            Label(MobileTaskActionCopy.deferTask, systemImage: "clock")
          }
          .tint(LorvexDesign.Palette.dueSoon)
          .disabled(isMutating || isBatchSelecting)
        }
      }
      .contextMenu {
        if !isBatchSelecting {
          if isResolved {
            reopenButton
              .disabled(isMutating)
          } else {
            Button {
              Task { await actions.complete() }
            } label: {
              Label(MobileTaskActionCopy.complete, systemImage: "checkmark.circle")
            }
            .disabled(isMutating)

            startOrPauseButton
              .disabled(isMutating)

            MobileDeferMenu(deferByDays: actions.deferByDays) {
              Label(MobileTaskActionCopy.deferTask, systemImage: "clock")
            }
            .disabled(isMutating)

            ForEach(LorvexTaskDelegationAction.available(for: task), id: \.self) { action in
              Button {
                Task { await actions.delegate(action, task) }
              } label: {
                Label(MobileTaskActionCopy.delegationAction(action), systemImage: action.systemImage)
              }
              .disabled(isMutating)
              .accessibilityIdentifier("task.row.\(action.identifier)")
            }

            moveToListMenu
          }
        }
      }
  }

  /// Every list but the one the task is in, so a task is filed from its row
  /// without opening it. Absent while the catalog holds no other list.
  @ViewBuilder
  private var moveToListMenu: some View {
    let current = task.listID ?? LorvexListNaming.inboxID
    let targets = actions.lists.filter { $0.id != current }
    if !targets.isEmpty {
      Menu {
        ForEach(targets) { list in
          Button {
            Task { await actions.moveToList(list.id) }
          } label: {
            MobileListMenuLabel(list: list)
          }
        }
      } label: {
        Label(MobileTaskActionCopy.moveToList, systemImage: "folder")
      }
      .disabled(isMutating)
      .accessibilityIdentifier("task.row.moveToList")
    }
  }

  private var reopenButton: some View {
    Button {
      Task { await actions.reopen() }
    } label: {
      Label(MobileTaskActionCopy.reopen, systemImage: "arrow.counterclockwise")
    }
  }

  /// Start on an open task that is not held up, Pause on a started one,
  /// nothing otherwise.
  @ViewBuilder
  private var startOrPauseButton: some View {
    if task.status == .open, !isHeldUp {
      Button {
        Task { await actions.start() }
      } label: {
        Label(MobileTaskActionCopy.start, systemImage: "play.circle")
      }
    } else if task.status == .inProgress {
      Button {
        Task { await actions.pause() }
      } label: {
        Label(MobileTaskActionCopy.pause, systemImage: "pause.circle")
      }
    }
  }
}

extension View {
  /// Attach the shared row actions (``MobileTaskRowActions``) as swipe actions
  /// and a context menu. Pass `isBatchSelecting: true` to disable them and hide
  /// the context menu while the row is in batch-selection mode, and
  /// `isHeldUp: true` for a task the core reports blocked by an unfinished
  /// task, which then offers no Start.
  func taskRowActions(
    task: LorvexTask,
    actions: MobileTaskRowActions,
    isMutating: Bool,
    isBatchSelecting: Bool,
    isHeldUp: Bool = false
  ) -> some View {
    modifier(
      MobileTaskRowActionsModifier(
        task: task, actions: actions, isMutating: isMutating, isBatchSelecting: isBatchSelecting,
        isHeldUp: isHeldUp))
  }
}
