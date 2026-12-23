import LorvexCore
import SwiftUI
#if os(watchOS)
  import WatchKit
#endif

/// Identifies the task whose actions sheet is open. The sheet reads the task
/// back from the store by id, so a started or paused task shows its current
/// state rather than the value it opened with.
struct LorvexWatchTaskReference: Identifiable, Hashable {
  let id: LorvexTask.ID
}

/// A task's actions on the wrist, under its title: Complete, Start or Pause,
/// Tomorrow, and Cancel. While the task waits on an unfinished task, Start
/// cannot be used and a line under the actions says why. The sheet closes after
/// an action, and as soon as the task leaves Today by any other path.
struct LorvexWatchTaskActionsSheet: View {
  @Bindable var store: LorvexWatchStore
  let taskID: LorvexTask.ID
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    if let task = store.tasks.first(where: { $0.id == taskID }) {
      let isBlocked = store.blockedTaskIDs.contains(task.id)
      List {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(userContent: task.title)
            .font(LorvexDesign.Typography.primaryEmphasis)
            .lineLimit(4)
          if let handoff = ScheduleHandoff(task: task, label: LorvexWatchCalmCopy.delegation) {
            handoff.caption
          }
        }
        .listRowBackground(Color.clear)
        Button {
          Task {
            await store.completeTask(id: task.id)
            #if os(watchOS)
              WKInterfaceDevice.current().play(store.error == nil ? .success : .failure)
            #endif
            dismiss()
          }
        } label: {
          Label(
            String(
              localized: "common.complete", defaultValue: "Complete",
              table: "Localizable", bundle: WatchL10n.bundle),
            systemImage: "checkmark.circle"
          )
          .font(.headline)
          .foregroundStyle(store.canMutateTasks ? LorvexDesign.Palette.done : Color.secondary)
        }
        .buttonStyle(.bordered)
        .tint(LorvexDesign.Palette.done)
        .disabled(!store.canMutateTasks)
        .accessibilityLabel(LorvexWatchCalmCopy.complete(task.title))
        .accessibilityIdentifier("watch.task.actions.complete")
        .listRowBackground(Color.clear)
        LorvexWatchStartPauseButton(store: store, task: task, isBlocked: isBlocked) { dismiss() }
          .listRowBackground(Color.clear)
        LorvexWatchDeferButton(store: store, task: task) { dismiss() }
          .listRowBackground(Color.clear)
        LorvexWatchCancelButton(store: store, task: task) { dismiss() }
          .listRowBackground(Color.clear)
        if let reason = store.taskActionUnavailableReason
          ?? (isBlocked && task.status == .open
            ? UserFacingError.Reason.taskStartBlocked.localizedMessage : nil)
        {
          Text(reason)
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
            .listRowBackground(Color.clear)
        }
      }
      .accessibilityIdentifier("watch.task.actions")
    } else {
      Color.clear
        .task { dismiss() }
    }
  }
}
