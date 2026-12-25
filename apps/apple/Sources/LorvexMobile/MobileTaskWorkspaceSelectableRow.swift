import LorvexCore
import SwiftUI

struct MobileTaskWorkspaceSelectableRow: View {
  let task: LorvexTask
  let isMutating: Bool
  let select: () -> Void
  let isBatchSelecting: Bool
  let isBatchSelected: Bool
  let isPreviewed: Bool
  let actions: MobileTaskRowActions
  /// See ``MobileTaskRowContent/isBlocked``. A blocked row offers no Start.
  var isBlocked = false
  var timeLabel: String? = nil
  /// The search the list is filtered by; empty outside a search. See
  /// ``LorvexTask/mobileSearchMatch(for:)``.
  var searchQuery = ""
  var listName: String? = nil
  var clock: MobileAgendaClock? = nil
  @Environment(\.lorvexTaskRowDay) private var rowDay
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  var body: some View {
    rowBody
      .draggable(LorvexTaskRef(id: task.id, title: task.title))
      .lorvexRowHoverEffect()
      .taskRowActions(
        task: task, actions: actions, isMutating: isMutating, isBatchSelecting: isBatchSelecting,
        isHeldUp: isBlocked
      )
  }

  /// Two layouts sharing the same row chrome:
  /// - Batch mode: the whole row is one select button led by the selection
  ///   checkbox (tapping anywhere toggles the selection). VoiceOver reads the
  ///   task, then whether it is selected; the hint says what a tap does.
  /// - Normal mode: a tappable completion circle sits beside a select button, as
  ///   sibling controls (not nested), so tapping the leading circle completes the
  ///   task while the rest of the row still opens it.
  @ViewBuilder
  private var rowBody: some View {
    let content = MobileTaskRowContent(
      task: task, isBlocked: isBlocked, showsLeadingCircle: false, timeLabel: timeLabel,
      searchMatch: task.mobileSearchMatch(for: searchQuery), searchQuery: searchQuery, listName: listName,
      timeZone: productTimeZone, rowDay: rowDay, clock: clock)

    if isBatchSelecting {
      Button(action: select) {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
          batchSelectionCheckbox
            .padding(.top, LorvexDesign.Spacing.xs)
          content.equatable()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(content.spokenLabel)
      .accessibilityHint(selectionHint)
      .accessibilityAddTraits(isBatchSelected ? [.isSelected] : [])
      .accessibilityIdentifier("mobile.tasks.selectable.\(task.id)")
    } else {
      HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
        MobileTaskCompletionCircle(
          task: task, isMutating: isMutating, complete: actions.complete,
          reopen: task.status == .completed ? actions.reopen : nil, listName: listName)
        Button(action: select) {
          content.equatable()
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(content.spokenLabel)
        .accessibilityAddTraits(isPreviewed ? [.isSelected] : [])
        .accessibilityIdentifier("mobile.tasks.selectable.\(task.id)")
      }
    }
  }

  /// The checkbox is decoration: the row's `isSelected` trait carries the state.
  private var batchSelectionCheckbox: some View {
    Image(systemName: isBatchSelected ? "checkmark.circle.fill" : "circle")
      .font(.title3)
      .foregroundStyle(isBatchSelected ? Color.accentColor : .secondary)
      .mobileTaskCircleFrame()
      .accessibilityHidden(true)
  }

  private var selectionHint: String {
    isBatchSelected
      ? String(
        localized: "tasks.batch.deselect", defaultValue: "Deselect task", table: "Localizable",
        bundle: MobileL10n.bundle)
      : String(
        localized: "tasks.batch.select_task", defaultValue: "Select task", table: "Localizable",
        bundle: MobileL10n.bundle)
  }
}
