import LorvexCore
import SwiftUI

/// The global quick-capture sheet — raised by the ＋ on Today / Tasks (and ⌘N).
/// Capture is an action, not a destination, so it lives in a sheet with the
/// native Cancel / Capture bar actions rather than occupying a primary tab.
struct MobileStoreCaptureSheet: View {
  @Bindable var store: MobileStore
  /// True when the presenting window is regular width, where the sheet shows as
  /// a card. The sheet's own size class reads compact there, so the presenter
  /// passes it in.
  var showsAsCard = false

  // Leave room for the title bar, fields and two lines of guidance.
  // A second detent lets the keyboard promote even a one-line draft to
  // full screen. Offer it only once the form has outgrown the short card.
  private static let shortCard: CGFloat = 340
  private static let tallCard: CGFloat = 530
  @ScaledMetric(relativeTo: .body) private var shortFormHeight: CGFloat = MobileStoreCaptureSheet.shortCard - 72
  @State private var needsTallCard = false
  @State private var creatingList = false
  @Environment(\.dynamicTypeSize) private var typeSize

  private var fieldLayout: AnyLayout {
    typeSize >= .xxxLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.s))
      : AnyLayout(HStackLayout(alignment: .top, spacing: LorvexDesign.Spacing.m))
  }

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
      Button {
        draft.wrappedValue.chooseList(id: nil, name: inbox, for: line)
      } label: {
        Label(inbox, systemImage: current == nil ? "checkmark" : "tray")
      }
      ForEach(lists) { list in
        Button {
          draft.wrappedValue.chooseList(id: list.id, name: list.displayName, for: line)
        } label: {
          if list.id == selection {
            Label {
              Text(userContent: list.displayName)
            } icon: {
              Image(systemName: "checkmark")
            }
          } else {
            MobileListMenuLabel(list: list)
          }
        }
      }
      Divider()
      Button {
        creatingList = true
      } label: {
        Label(
          String(localized: "lists.new", defaultValue: "New List", table: "Localizable", bundle: MobileL10n.bundle),
          systemImage: "folder.badge.plus")
      }
      .accessibilityIdentifier("mobileCapture.newList")
    } label: {
      MobileCaptureOption(
        header: label, title: current?.displayName ?? inbox,
        icon: current?.icon, fallback: MobileIconTile.fallbackSymbol(for: current),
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
    let plan = draft.wrappedValue.plan
    let lines = plan.titles
    let line = store.captureLine(in: plan, keepTitle: draft.wrappedValue.keepsOriginalTitle)
    let today = store.logicalTodayString
    let resolved = line.map { draft.wrappedValue.resolved($0, logicalDay: today) }
    let showsDatePickers = line?.recurrence == nil
    let preview = resolved.map { LorvexCapturePreview(parse: $0, logicalDay: today) } ?? .empty
    let day = Binding<Date?>(
      get: {
        guard let resolved else { return draft.wrappedValue.defaultPlannedDate }
        return resolved.resolvedPlannedDayOffset.flatMap {
          PlannedDayBridge.storageDate(forLogicalDay: today, addingDays: $0)
        }
      },
      set: { draft.wrappedValue.chooseDay($0, for: line, logicalDay: today) })
    let deadline = Binding<Date?>(
      get: {
        guard let resolved else { return draft.wrappedValue.defaultDueDate }
        return resolved.dueDayOffset.flatMap {
          PlannedDayBridge.storageDate(forLogicalDay: today, addingDays: $0)
        }
      },
      set: { draft.wrappedValue.chooseDeadline($0, for: line, logicalDay: today) })
    NavigationStack {
      ScrollView {
        MobileCaptureSections(
          draft: draft,
          isCapturing: store.isCapturing || store.closingCaptureDraft != nil,
          preview: preview,
          plan: plan,
          previewLine: { store.batchPreview($0, draft: draft.wrappedValue) },
          destinations: {
            fieldLayout {
              listMenu(line: line, selection: store.captureListID(for: draft.wrappedValue, parsed: resolved))
              if showsDatePickers {
                MobileCaptureDayButton(
                  selection: day, logicalDay: today,
                  field: .plan(hasTime: line?.startMinutes != nil))
                MobileCaptureDayButton(
                  selection: deadline, logicalDay: today, field: .deadline)
              }
            }
            .padding(.vertical, LorvexDesign.Spacing.s)
            let facts = preview.words.filter {
              $0.id != "list" && !(showsDatePickers && ($0.id == "when" || $0.id == "due"))
            }
            if !facts.isEmpty {
              MobileCaptureFacts(words: facts)
            }
          }
        ) {
          await store.submitCaptureDraft()
        }
        .onGeometryChange(for: Bool.self) { proxy in
          showsAsCard && proxy.size.height > shortFormHeight
        } action: { overflow in
          // Removing a word or changing a date must not move the cursor
          // back down the screen while the user is still typing.
          if overflow { needsTallCard = true }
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
          MobileDraftCancelButton(
            requiresConfirmation: { draft.wrappedValue.requiresDiscardConfirmation },
            discard: discard
          )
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
          .keyboardShortcut(.return, modifiers: .command)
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
          .accessibilityValue(plan.offersChoice ? "\(MobileDestination.tasks.title) (\(lines.count.formatted()))" : "")
          .accessibilityIdentifier("mobileCapture.confirm")
        }
      }
    }
    .sheet(isPresented: $creatingList) {
      MobileStoreCreateListSheet(store: store, isPresented: $creatingList, destination: .capture)
        .mobileSheetErrorAlert()
    }
    .interactiveDismissDisabled(store.isCapturing || store.captureDraft.requiresDiscardConfirmation)
    .mobileCompactEditorSheetPresentation(
      cardHeight: showsAsCard ? (needsTallCard ? Self.tallCard : Self.shortCard) : nil,
      allowsExpansion: !showsAsCard || needsTallCard)
  }
}
