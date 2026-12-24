import LorvexCore
import SwiftUI

/// One write: which items, what happened, and when. A row that opens is a button with a chevron; the
/// others have a button that shows the item in the main window.
struct AssistantActivityRow: View {
  let store: AppStore
  let entry: AssistantActivity
  let isOpen: Bool
  /// True while an undo is being saved.
  @Binding var isSaving: Bool
  let toggle: () -> Void
  let show: (LorvexDeepLinkRoute) -> Void
  let restore: ([AssistantActivity.Item]) -> Void
  let archive: ([AssistantActivity.Item]) -> Void
  /// Opens the page that brings back deleted items.
  let recover: () -> Void
  /// Called once a task was reopened.
  let changed: () -> Void

  /// Why a task could not be reopened.
  @State private var problem: String?

  /// The recorded change of a write to one item.
  private var changeID: String? { entry.items.count == 1 ? entry.items[0].changeID : nil }
  private var opens: Bool {
    changeID != nil || entry.items.count > 1 || entry.items.contains(where: entry.canReopen)
  }

  private func route(to item: AssistantActivity.Item) -> LorvexDeepLinkRoute? {
    entry.route(to: item, today: store.logicalTodayDateString)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if opens {
        Button(action: toggle) {
          HStack(spacing: LorvexDesign.Spacing.s) {
            summary
            Image(systemName: isOpen ? "chevron.down" : "chevron.forward")
              .imageScale(.small).foregroundStyle(.secondary)
              .frame(width: AssistantActivityLayout.trailingWidth).accessibilityHidden(true)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityHint(Text(AssistantActivityLayout.disclosureHint))
        .accessibilityIdentifier("assistant.activity.disclosure")
      } else {
        HStack(spacing: LorvexDesign.Spacing.s) {
          summary.accessibilityElement(children: .combine)
          if let item = entry.items.first,
            item.isArchived || entry.isRecoverable(item) || route(to: item) != nil
          {
            itemButton(item)
          } else {
            Color.clear.frame(width: AssistantActivityLayout.trailingWidth, height: 1)
          }
        }
      }
      if isOpen && opens { details.padding(.leading, LorvexDesign.Spacing.xl) }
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
          .lineLimit(isOpen && entry.items.count == 1 ? nil : 2)
        LorvexFactsLine(entry.facts(logicalDay: store.logicalTodayDateString))
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 0)
      Text(LorvexDateFormatters.clockTime(entry.date, timeZone: store.logicalTimeZone))
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .fixedSize()
    }
  }

  @ViewBuilder private var details: some View {
    if let changeID {
      AssistantEditReview(store: store, entryID: changeID, isSaving: $isSaving)
      if let item = entry.items.first {
        if item.isArchived {
          Button(Self.restoreLabel) { restore([item]) }
        } else if let route = route(to: item) {
          Button(Self.showLabel) { show(route) }
        }
      }
    } else if entry.items.count == 1, let item = entry.items.first {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Button(Self.reopenLabel) { reopen([item]) }
          .disabled(isSaving)
          .accessibilityIdentifier("assistant.activity.reopen")
        if let route = route(to: item) {
          Button(Self.showLabel) { show(route) }
        }
      }
      refusal
    } else {
      AssistantActivityItems(
        store: store, entry: entry, isSaving: $isSaving, reopen: reopen, restore: restore,
        archive: archive, action: itemButton)
      refusal
    }
  }

  @ViewBuilder private var refusal: some View {
    if let problem {
      Label(problem, systemImage: "exclamationmark.circle")
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func reopen(_ items: [AssistantActivity.Item]) {
    guard !isSaving else { return }
    isSaving = true
    Task {
      problem = await store.reopenAssistantFinishedTasks(items)
      isSaving = false
      changed()
    }
  }

  @ViewBuilder private func itemButton(_ item: AssistantActivity.Item) -> some View {
    if item.isArchived {
      LorvexIconButton(
        systemImage: "arrow.uturn.backward", label: Self.restoreLabel,
        accessibilityIdentifier: "assistant.activity.restore"
      ) { restore([item]) }
    } else if entry.isRecoverable(item) {
      LorvexIconButton(
        systemImage: "arrow.uturn.backward.circle", label: LorvexDeletedItemRecovery.title,
        accessibilityIdentifier: "assistant.activity.recover", action: recover)
    } else if let route = route(to: item) {
      LorvexIconButton(
        systemImage: "arrow.up.forward.app", label: Self.showLabel,
        accessibilityIdentifier: "assistant.activity.show"
      ) { show(route) }
    }
  }

  static var reopenLabel: String {
    String(localized: "common.reopen", defaultValue: "Reopen", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var archiveLabel: String {
    String(localized: "habits.row.archive", defaultValue: "Archive", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  static var restoreLabel: String {
    String(
      localized: "habits.row.restore", defaultValue: "Restore", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private static var showLabel: String {
    String(
      localized: "sticky.open_in_app", defaultValue: "Open in Lorvex", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
}

enum AssistantActivityLayout {
  static let trailingWidth: CGFloat = 28

  static var disclosureHint: String {
    String(
      localized: "settings.advanced.a11y_hint", defaultValue: "Shows or hides more detail.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
