import LorvexCore
import SwiftUI

/// Start belongs to the person doing the work. Keep the same shortcut in
/// Today, task details and the leading swipe. An explicit Start in the row
/// menu is still possible while working in parallel with an assistant.
enum MobileTaskWorkShortcut {
  case start, pause

  static func resolve(status: LorvexTask.Status, handoff: LorvexTaskDelegationMarker?) -> Self? {
    switch status {
    case .open: handoff == .withAssistant ? nil : .start
    case .inProgress: .pause
    default: nil
    }
  }
}

/// A single line of verbs directly under the title, or below the handoff
/// when there is one. Keep the work button from Today. Drop secondary
/// symbols before wrapping, and keep the font at the person's chosen size.
struct MobileTaskActionSection: View {
  let task: LorvexTask
  let isMutating: Bool
  let isHeldUp: Bool?
  let actions: MobileTaskRowActions
  let markSomeday: () async -> Void
  let moveToOpen: () async -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  enum Action: Hashable {
    case start, pause, moveToOpen, deferTask, someday
  }

  static func choices(for status: LorvexTask.Status, handoff: LorvexTaskDelegationMarker?) -> [Action] {
    switch MobileTaskWorkShortcut.resolve(status: status, handoff: handoff) {
    case .start: [.start, .deferTask, .someday]
    case .pause: [.pause, .deferTask]
    case nil:
      switch status {
      case .someday: [.moveToOpen, .deferTask]
      case .open: [.deferTask, .someday]
      default: []
      }
    }
  }

  var body: some View {
    let choices = Self.choices(for: task.status, handoff: LorvexTaskDelegationMarker(task: task))
    if !choices.isEmpty {
      Section {
        ViewThatFits(in: .horizontal) {
          if !dynamicTypeSize.isAccessibilitySize {
            HStack(spacing: LorvexDesign.Spacing.s) {
              buttons(choices, symbols: true)
            }.fixedSize(horizontal: true, vertical: false)
            HStack(spacing: LorvexDesign.Spacing.s) {
              buttons(choices, symbols: false)
            }.fixedSize(horizontal: true, vertical: false)
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            buttons(choices, symbols: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(isMutating)
        .listRowInsets(
          EdgeInsets(
            top: 0, leading: 0, bottom: 0, trailing: 0)
        )
        .listRowBackground(Color.clear)
      } footer: {
        if isHeldUp == true && choices.contains(.start) {
          Text(Self.heldUpReason)
            .foregroundStyle(Color.primary.opacity(0.72))
            .accessibilityIdentifier("task.detail.start.heldUpReason")
        }
      }
      .mobileListSectionSpacing(LorvexDesign.Spacing.m)
    }
  }

  private static var heldUpReason: String {
    UserFacingError.Reason.taskStartBlocked.localizedMessage
  }

  // ViewThatFits may measure a candidate off the main actor. Keep the
  // branches static so SwiftUI never evaluates a main-actor ForEach there.
  @ViewBuilder
  private func buttons(_ choices: [Action], symbols: Bool) -> some View {
    if choices.contains(.start) {
      workButton(MobileTaskActionCopy.start, symbol: "play.fill", symbols: symbols, perform: actions.start)
        .disabled(isHeldUp != false)
        .accessibilityHint(isHeldUp == true ? Self.heldUpReason : "")
        .accessibilityIdentifier("task.detail.start")
    }
    if choices.contains(.pause) {
      workButton(MobileTaskActionCopy.pause, symbol: "pause.fill", symbols: symbols, perform: actions.pause)
        .accessibilityIdentifier("task.detail.pause")
    }
    if choices.contains(.moveToOpen) {
      workButton(
        String(
          localized: "action.move_to_open", defaultValue: "Move to Open", table: "Localizable",
          bundle: MobileL10n.bundle),
        symbol: "arrow.up.circle", symbols: symbols, perform: moveToOpen
      )
      .accessibilityIdentifier("task.detail.moveToOpen")
    }
    if choices.contains(.deferTask) {
      MobileDeferMenu(deferByDays: actions.deferByDays) {
        secondaryLabel(MobileTaskActionCopy.deferTask, symbol: "clock.arrow.circlepath", symbols: symbols)
      }
      .menuStyle(.button)
      .buttonStyle(LorvexTileButtonStyle())
      .accessibilityIdentifier("task.detail.defer")
    }
    if choices.contains(.someday) {
      Button {
        Task { await markSomeday() }
      } label: {
        secondaryLabel(
          String(
            localized: "task_detail.tile.someday", defaultValue: "Someday", table: "Localizable",
            bundle: MobileL10n.bundle), symbol: "moon", symbols: symbols)
      }
      .buttonStyle(LorvexTileButtonStyle())
      .accessibilityIdentifier("task.detail.moveToSomeday")
    }
  }

  /// After a reply, the assistant's result comes first.
  private var emphasizesWork: Bool { LorvexTaskDelegationMarker(task: task) == nil }

  @ViewBuilder
  private func workButton(
    _ title: String, symbol: String, symbols: Bool, perform: @escaping () async -> Void
  ) -> some View {
    if emphasizesWork {
      Button {
        Task { await perform() }
      } label: {
        Label(title, systemImage: symbol)
      }
      .buttonStyle(LorvexWorkButtonStyle())
    } else {
      Button {
        Task { await perform() }
      } label: {
        secondaryLabel(title, symbol: symbol, symbols: symbols)
      }
      .buttonStyle(LorvexTileButtonStyle())
    }
  }

  // Read isEnabled inside each button. The task can be available while
  // Start alone waits on a prerequisite.
  private struct ActionContrast: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
      content.foregroundStyle(isEnabled ? Color.primary : Color.secondary)
    }
  }

  private func secondaryLabel(_ title: String, symbol: String, symbols: Bool) -> some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      if symbols {
        Image(systemName: symbol).imageScale(.small).accessibilityHidden(true)
      }
      Text(title).fixedSize(horizontal: false, vertical: true)
    }
    .font(LorvexDesign.Typography.secondaryText.weight(.medium))
    .modifier(ActionContrast())
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .frame(minWidth: 44, minHeight: 44)
    .background(LorvexDesign.Palette.card, in: Capsule())
    .contentShape(Rectangle())
  }
}

/// Keep both handoff choices with the assistant's context. A long translation
/// or large text gives each its own line and the full width of the row.
struct MobileTaskDelegationActions: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let task: LorvexTask
  let isMutating: Bool
  let delegate: (LorvexTaskDelegationAction) async -> Void

  var body: some View {
    let actions = LorvexTaskDelegationAction.available(for: task)
    if let first = actions.first {
      Group {
        if let second = actions.dropFirst().first {
          ViewThatFits(in: .horizontal) {
            if !dynamicTypeSize.isAccessibilitySize {
              HStack(spacing: LorvexDesign.Spacing.l) {
                button(first)
                button(second, secondary: true)
              }
              .fixedSize(horizontal: true, vertical: false)
              // Drop decorative glyphs before spending another row on actions.
              HStack(spacing: LorvexDesign.Spacing.m) {
                button(first, showsSymbol: false)
                button(second, showsSymbol: false, secondary: true)
              }
              .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
              button(first, fillsRow: true)
              button(second, fillsRow: true, secondary: true)
            }
          }
        } else {
          button(first)
        }
      }
      .font(.subheadline.weight(.medium))
      .buttonStyle(LorvexTileButtonStyle())
      .opacity(isMutating ? 0.48 : 1)
      .disabled(isMutating)
      .listRowInsets(
        EdgeInsets(
          top: dynamicTypeSize.isAccessibilitySize ? LorvexDesign.Spacing.m : LorvexDesign.Spacing.xs,
          leading: LorvexDesign.Spacing.l,
          bottom: dynamicTypeSize.isAccessibilitySize ? LorvexDesign.Spacing.m : LorvexDesign.Spacing.xs,
          trailing: LorvexDesign.Spacing.l))
    }
  }

  private func button(
    _ action: LorvexTaskDelegationAction, showsSymbol: Bool = true, fillsRow: Bool = false, secondary: Bool = false
  )
    -> some View
  {
    // Acknowledge the reply here. Starting work becomes prominent again once it is read.
    let primary = action == .markRead
    let ink = secondary ? Color.primary : LorvexDesign.Palette.accent
    return Button {
      Task { await delegate(action) }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        if showsSymbol {
          Image(systemName: action.systemImage).imageScale(.small).accessibilityHidden(true)
        }
        Text(MobileTaskActionCopy.delegationAction(action))
          .fixedSize(horizontal: false, vertical: true)
      }
      .fontWeight(primary ? .semibold : .medium)
      .foregroundStyle(primary ? LorvexDesign.Palette.card : ink)
      .multilineTextAlignment(fillsRow ? .center : .leading)
      .padding(.horizontal, primary || fillsRow ? LorvexDesign.Spacing.m : 0)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .frame(maxWidth: fillsRow ? .infinity : nil, minHeight: fillsRow ? 52 : nil, alignment: .center)
      .background {
        if primary {
          RoundedRectangle(
            cornerRadius: fillsRow ? LorvexDesign.Radius.m : LorvexDesign.Radius.card, style: .continuous
          )
          .fill(Color.primary)
        } else if fillsRow {
          RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
            .fill(LorvexDesign.Palette.insetFill)
        }
      }
      .frame(
        minHeight: dynamicTypeSize.isAccessibilitySize ? 52 : 44, alignment: .leading
      )
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier("task.detail.\(action.identifier)")
  }
}
