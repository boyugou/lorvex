import SwiftUI
#if os(watchOS)
  import WatchKit
#endif

/// Quick capture: a title field, submitted by the keyboard's or dictation's
/// Done. A title that could not be saved stays in the field, and only then does
/// a button under it offer to save it again. The section has no header, since
/// the field already names the action.
struct LorvexWatchCaptureSection: View {
  @Bindable var store: LorvexWatchStore

  var body: some View {
    Section {
      TextField(
        String(
          localized: "watch.capture.placeholder", defaultValue: "New task",
          table: "Localizable", bundle: WatchL10n.bundle), text: $store.captureTitle
      )
      #if os(watchOS)
        .textInputAutocapitalization(.sentences)
      #endif
      .disabled(store.captureUnavailableReason != nil)
      .onSubmit(capture)
      .accessibilityLabel(
        String(
          localized: "watch.capture.title.a11y", defaultValue: "New task title",
          table: "Localizable", bundle: WatchL10n.bundle)
      )
      .accessibilityIdentifier("watch.capture.title")

      if store.canCaptureTask {
        Button(action: capture) {
          Label(
            String(
              localized: "watch.capture.submit", defaultValue: "Capture",
              table: "Localizable", bundle: WatchL10n.bundle),
            systemImage: "plus.circle.fill"
          )
          .font(.headline)
        }
        .accessibilityLabel(
          String(
            localized: "watch.capture.submit.a11y", defaultValue: "Capture task",
            table: "Localizable", bundle: WatchL10n.bundle)
        )
        .accessibilityIdentifier("watch.capture.submit")
      }

      if let title = store.pendingCaptureTitle {
        Label(title, systemImage: "clock.arrow.circlepath")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .accessibilityLabel(
            String(
              format: String(
                localized: "watch.capture.pending.a11y", defaultValue: "Pending task: %@",
                table: "Localizable", bundle: WatchL10n.bundle), title))
      } else if let failure = store.actionFailureText {
        LorvexWatchActionFailureLine(text: failure)
      } else if let reason = store.captureUnavailableReason {
        Text(reason)
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func capture() {
    guard store.canCaptureTask else { return }
    Task {
      await store.captureTask()
      #if os(watchOS)
        WKInterfaceDevice.current().play(store.error == nil ? .success : .failure)
      #endif
    }
  }
}
