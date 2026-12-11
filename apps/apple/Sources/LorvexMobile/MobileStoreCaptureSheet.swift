import LorvexCore
import SwiftUI

/// The global quick-capture sheet — raised by the ＋ on Today / Tasks (and ⌘N).
/// Capture is an action, not a destination, so it lives in a sheet with the
/// native Cancel / Capture bar actions rather than occupying a primary tab.
struct MobileStoreCaptureSheet: View {
  @Bindable var store: MobileStore
  @State private var confirmsDiscard = false
  /// True when the presenting window is regular width, where the sheet shows as
  /// a card. The sheet's own size class reads compact there, so the presenter
  /// passes it in.
  var showsAsCard = false

  /// Points the form needs as a card at the default text size: the title and a
  /// two-line preview, the notes box, and the hint under it in a script whose
  /// lines run tall, such as Telugu.
  private static let cardHeight: CGFloat = 530

  private func discard() {
    store.captureDraft = MobileCaptureDraft()
    store.isPresentingCapture = false
  }

  private var lineNamesItsList: Bool {
    let titles = store.captureDraft.parsedTitles
    guard !store.captureDraft.keepsOriginalTitle, titles.count == 1, let title = titles.first
    else { return false }
    return store.captureParse(title).listID != nil
  }

  private var listMenu: some View {
    let lists = (store.lists?.lists ?? []).filter { !$0.isArchived && !$0.isInbox }
    let current = lists.first { $0.id == store.captureDraft.defaultListID }
    let inbox = LorvexListNaming.localizedInboxName
    let label = String(
      localized: "task_detail.picker.list", defaultValue: "List",
      table: "Localizable", bundle: MobileL10n.bundle)
    return Menu {
      Button { store.captureDraft.defaultListID = nil } label: {
        Label(inbox, systemImage: store.captureDraft.defaultListID == nil ? "checkmark" : "tray")
      }
      ForEach(lists) { list in
        Button { store.captureDraft.defaultListID = list.id } label: {
          if list.id == store.captureDraft.defaultListID {
            Label { Text(userContent: list.displayName) } icon: { Image(systemName: "checkmark") }
          } else {
            MobileListMenuLabel(list: list)
          }
        }
      }
    } label: {
      LabeledContent(label) {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          Text(userContent: current?.displayName ?? inbox)
          Image(systemName: "chevron.up.chevron.down")
            .accessibilityHidden(true)
        }
        .foregroundStyle(.secondary)
      }
    }
    .disabled(store.isCapturing)
    .accessibilityLabel(label)
    .accessibilityValue(current?.displayName ?? inbox)
    .accessibilityIdentifier("mobileCapture.list")
  }

  var body: some View {
    NavigationStack {
      Form {
        if !lineNamesItsList { Section { listMenu } }
        MobileCaptureSections(
          draft: $store.captureDraft,
          isCapturing: store.isCapturing,
          preview: store.capturePreview
        ) {
          await store.submitCaptureDraft()
        }
      }
      // Long capture form with multi-line notes: let the user swipe the scroll to
      // dismiss the keyboard.
      .scrollDismissesKeyboard(.interactively)
      .mobileSheetTitle(
        String(
          localized: "capture.sheet.title", defaultValue: "Capture", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(
              localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
              bundle: MobileL10n.bundle)
          ) {
            if store.captureDraft.hasContent { confirmsDiscard = true }
            else { discard() }
          }
          .disabled(store.isCapturing)
          .accessibilityIdentifier("mobileCapture.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task { await store.submitCaptureDraft() }
          } label: {
            if store.isCapturing {
              ProgressView().tint(.white)
            } else {
              Text(
                String(
                  localized: "common.add", defaultValue: "Add", table: "Localizable",
                  bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!store.captureDraft.canSubmit || store.isCapturing)
          .accessibilityLabel(
            store.isCapturing
              ? String(
                localized: "capture.capturing_task.a11y", defaultValue: "Capturing task",
                table: "Localizable", bundle: MobileL10n.bundle)
              : String(
                localized: "capture.capture_task.a11y", defaultValue: "Capture task",
                table: "Localizable", bundle: MobileL10n.bundle)
          )
          .accessibilityIdentifier("mobileCapture.confirm")
        }
      }
      .alert(
        String(
          localized: "capture.discard_title", defaultValue: "Discard unsaved changes?",
          table: "Localizable", bundle: MobileL10n.bundle),
        isPresented: $confirmsDiscard
      ) {
        Button(
          String(
            localized: "capture.discard", defaultValue: "Discard",
            table: "Localizable", bundle: MobileL10n.bundle),
          role: .destructive, action: discard)
        Button(role: .cancel) {} label: {
          Text(String(
            localized: "common.cancel", defaultValue: "Cancel",
            table: "Localizable", bundle: MobileL10n.bundle))
        }
      }
    }
    .interactiveDismissDisabled(store.isCapturing || store.captureDraft.hasContent)
    .mobileCompactEditorSheetPresentation(cardHeight: showsAsCard ? Self.cardHeight : nil)
  }
}
