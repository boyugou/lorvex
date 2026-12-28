import LorvexCore
import SwiftUI

#if os(watchOS)
  import WatchKit
#endif

/// A row uses its priority circle. For a task in progress, name the action
/// explicitly so it can't be mistaken for a timer control.
struct LorvexWatchCompleteButton: View {
  enum Style {
    /// `glyph` is the open circle's symbol: the plain ring, or the one that
    /// marks the task's priority while Differentiate Without Color is on.
    case circle(tint: Color, glyph: String = "circle")
    case labeled
  }

  let title: String
  let style: Style
  let isEnabled: Bool
  /// Completes the task and reports whether the action went through.
  let complete: () async -> Bool
  @State private var isCompleting = false

  var body: some View {
    Group {
      switch style {
      case .circle(let tint, let glyph):
        Button(action: trigger) {
          Image(systemName: isCompleting ? "checkmark.circle.fill" : glyph)
            .font(.title3)
            .foregroundStyle(isCompleting ? LorvexDesign.Palette.done : tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 28, height: 28)
            // The glyph stays row-sized; the tap target reaches the 44 pt the
            // wrist needs.
            .contentShape(.interaction, Circle().inset(by: -8))
        }
        .buttonStyle(.plain)
      case .labeled:
        Button(action: trigger) {
          LorvexWatchCompleteLabel(isCompleting: isCompleting)
        }
        .buttonStyle(.bordered)
        .tint(LorvexDesign.Palette.done)
      }
    }
    .disabled(!isEnabled || isCompleting)
    .accessibilityLabel(LorvexWatchCalmCopy.complete(title))
  }

  private func trigger() {
    guard isEnabled, !isCompleting else { return }
    lorvexAnimated(LorvexDesign.Motion.pop) {
      isCompleting = true
    }
    Task {
      try? await Task.sleep(for: .milliseconds(300))
      let succeeded = await complete()
      #if os(watchOS)
        WKInterfaceDevice.current().play(succeeded ? .success : .failure)
      #endif
      isCompleting = false
    }
  }
}

/// Keep the running task and its action sheet recognizable as the same action.
struct LorvexWatchCompleteLabel: View {
  var isCompleting = false
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Label(
      String(
        localized: "common.complete", defaultValue: "Complete",
        table: "Localizable", bundle: WatchL10n.bundle),
      systemImage: isCompleting ? "checkmark.circle.fill" : "checkmark.circle"
    )
    .font(.headline)
    .foregroundStyle(isEnabled || isCompleting ? LorvexDesign.Palette.done : Color.secondary)
    .contentTransition(.symbolEffect(.replace))
  }
}
