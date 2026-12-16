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
    store.closeCaptureEmptyingDraft()
  }

  /// The draft the sheet shows: the one being edited, or, while the sheet
  /// slides away after Add or Discard, the draft as it stood then, which
  /// nothing edits.
  private var draft: Binding<MobileCaptureDraft> {
    if let closing = store.closingCaptureDraft { return .constant(closing) }
    return $store.captureDraft
  }

  private func listMenu(line: LorvexCaptureParse?, selection: String?) -> some View {
    let lists = (store.lists?.lists ?? []).filter { !$0.isArchived && !$0.isInbox }
    let current = lists.first { $0.id == selection }
    let inbox = LorvexListNaming.localizedInboxName
    let label = String(
      localized: "task_detail.picker.list", defaultValue: "List",
      table: "Localizable", bundle: MobileL10n.bundle)
    return Menu {
      Button { draft.wrappedValue.chooseList(id: nil, name: inbox, for: line) } label: {
        Label(inbox, systemImage: current == nil ? "checkmark" : "tray")
      }
      ForEach(lists) { list in
        Button { draft.wrappedValue.chooseList(id: list.id, name: list.displayName, for: line) } label: {
          if list.id == selection {
            Label { Text(userContent: list.displayName) } icon: { Image(systemName: "checkmark") }
          } else {
            MobileListMenuLabel(list: list)
          }
        }
      }
    } label: {
      MobileCaptureOption(
        title: current?.displayName ?? inbox,
        icon: current?.icon, fallback: "tray.fill",
        tint: current.flatMap { Color(lorvexHex: $0.color) } ?? LorvexDesign.Palette.accent)
    }
    .buttonStyle(.plain)
    .disabled(store.isCapturing)
    .accessibilityLabel(label)
    .accessibilityValue(current?.displayName ?? inbox)
    .accessibilityIdentifier("mobileCapture.list")
  }

  var body: some View {
    let draft = self.draft
    let lines = draft.wrappedValue.parsedTitles
    let line = lines.count == 1 && !draft.wrappedValue.keepsOriginalTitle
      ? lines.first.map(store.captureParse) : nil
    let today = store.logicalTodayString
    let resolved = line.map { draft.wrappedValue.resolved($0, logicalDay: today) }
    let showDay = line?.recurrence == nil
    let day = Binding<Date?>(
      get: {
        guard let resolved else { return draft.wrappedValue.defaultPlannedDate }
        return resolved.resolvedPlannedDayOffset.flatMap {
          PlannedDayBridge.storageDate(forLogicalDay: today, addingDays: $0)
        }
      },
      set: { draft.wrappedValue.chooseDay($0, for: line, logicalDay: today) })
    NavigationStack {
      ScrollView {
        MobileCaptureSections(
          draft: draft,
          isCapturing: store.isCapturing,
          preview: resolved.map { LorvexCapturePreview(parse: $0, logicalDay: today) } ?? .empty,
          lines: lines,
          previewLine: { store.batchPreview($0, draft: draft.wrappedValue) },
          showsDayPicker: showDay,
          destinations: {
            LorvexFlowLayout(spacing: LorvexDesign.Spacing.m,
              lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
              listMenu(line: line, selection: resolved?.listID ?? draft.wrappedValue.defaultListID)
              if showDay {
                MobileCaptureDayButton(selection: day, logicalDay: today,
                  hasTime: line?.startMinutes != nil, replacesDay: line?.plannedDayOffset != nil)
              }
            }
          }
        ) {
          await store.submitCaptureDraft()
        }
      }
      .onChange(of: lines) {
        guard !draft.wrappedValue.keepsOriginalTitle, draft.wrappedValue.corrections != .init() else { return }
        draft.wrappedValue.corrections.retainMatches(in: line)
      }
      .scrollBounceBehavior(.basedOnSize)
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
            if draft.wrappedValue.requiresDiscardConfirmation { confirmsDiscard = true }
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
          .disabled(!draft.wrappedValue.canSubmit || store.isCapturing)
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
    .interactiveDismissDisabled(store.isCapturing || store.captureDraft.requiresDiscardConfirmation)
    .mobileCompactEditorSheetPresentation(cardHeight: showsAsCard ? Self.cardHeight : nil)
  }
}
