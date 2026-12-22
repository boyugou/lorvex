import LorvexCore
import SwiftUI
#if DEBUG
  import LorvexCloudSync
#endif

struct MobileSuggestionReview: View {
  private typealias Copy = MobileSuggestionCopy
  private enum Leave { case close, openSaved, switchTo(TaskSuggestion), decline }
  let store: MobileStore
  @Binding var session: MobileSuggestionSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size
  #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    /// A single short offer fits above the task list. Start expanded for
    /// additional fields, long text, a comparison or an interrupted decision.
    private var isShortOffer: Bool {
      guard width == .compact, height == .regular, size <= .large,
        session.receipt == nil, cards.count == 1, editable, comparison == nil, failure == nil, notice == nil,
        let offer = selected.proposal, offer.draft.title.count <= 35, selected.reason.count <= 80,
        !offer.draft.title.contains("\n"), !selected.reason.contains("\n"),
        offer.checklist.isEmpty, offer.reminders.isEmpty, offer.draft.notes.isEmpty,
        offer.draft.recurrence == nil, offer.draft.dueDate == nil, offer.draft.plannedDate == nil,
        offer.draft.plannedTime == nil, offer.draft.availableFrom == nil, offer.draft.estimatedMinutes == nil,
        offer.draft.tags?.isEmpty != false, offer.draft.dependsOn?.isEmpty != false
      else { return false }
      return true
    }
  #endif
  @State private var selected: TaskSuggestion
  @State private var draft: TaskProposal?
  @State private var comparison: TaskSuggestionMatch?
  @State private var busy = false
  @State private var leave: Leave?
  @State private var failure: String?
  @State private var reminderCheck = Date()
  private var reminders: SuggestionReminderReview {
    SuggestionReminderReview(draft?.reminders ?? [], now: reminderCheck)
  }

  init(store: MobileStore, card: TaskSuggestion, session: Binding<MobileSuggestionSession>) {
    _session = session
    self.store = store
    _selected = State(initialValue: card)
    _draft = State(initialValue: card.proposal)
    _comparison = State(initialValue: card.match)
  }

  private var cards: [TaskSuggestion] { store.reviewCards }
  private var latest: TaskSuggestion? { cards.first { $0.reviewID == selected.reviewID } }
  private var current: Bool { latest?.id == selected.id }
  @State private var notice: String?
  #if DEBUG
    private var phase: SharedSuggestionReview.Phase {
      store.sharedReviewItems.first { $0.card.id == selected.id }?.phase ?? .ready
    }
  #endif
  private var editable: Bool {
    #if DEBUG
      if phase != .ready { return false }
    #endif
    // The store removes the card before refreshing its other screens.
    // Leave this disabled editor in place until its replacement is ready.
    return busy || current
  }

  private var edits: SuggestionDraftEdit? {
    guard let original = selected.proposal, let draft, original != draft else { return nil }
    return SuggestionDraftEdit(version: selected.id, original: original, value: draft)
  }

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        let wide = proxy.size.width >= 740 && !size.isAccessibilitySize
        HStack(spacing: 0) {
          if wide {
            List(cards) { card in
              Button {
                request(.switchTo(card))
              } label: {
                VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
                  Text(verbatim: card.title).font(.headline)
                  #if DEBUG
                    Text(verbatim: store.deliveryLabel(card) ?? card.reason)
                      .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                  #else
                    Text(verbatim: card.reason).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                  #endif
                }
                .padding(.vertical, LorvexDesign.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .listRowBackground(card.id == selected.id ? Color.accentColor.opacity(0.12) : Color.clear)
              .accessibilityAddTraits(card.id == selected.id ? .isSelected : [])
            }
            .listStyle(.plain)
            .mobileSystemContentMargins()
            .frame(width: min(340, proxy.size.width * 0.34))
            Divider()
          }
          editor(pinActions: proxy.size.height >= 320 && !size.isAccessibilitySize && comparison == nil)
            .toolbar {
              if !wide && cards.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                  Menu {
                    ForEach(cards) { card in
                      Button {
                        request(.switchTo(card))
                      } label: {
                        if card.id == selected.id {
                          Label(card.title, systemImage: "checkmark")
                        } else {
                          Text(verbatim: card.title)
                        }
                      }
                    }
                  } label: {
                    HStack(spacing: LorvexDesign.Spacing.xs) {
                      Image(systemName: "list.bullet")
                      Text(cards.count, format: .number).monospacedDigit()
                    }
                    .accessibilityLabel(Copy.label)
                    .accessibilityValue(Text(cards.count, format: .number))
                  }
                }
              }
            }
        }
        .disabled(busy)
      }
      .mobileSheetTitle(Copy.label)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(Copy.done) { request(.close) }.disabled(busy)
        }
      }
    }
    #if os(iOS)
      .mobileEditorSheetPresentation(opensFullHeight: !isShortOffer)
    #else
      .mobileSystemContentMargins()
    #endif
    .task(id: draft?.reminders) {
      await SuggestionReminderReview.observe(draft?.reminders ?? []) { reminderCheck = $0 }
    }
    .lineLimit(nil)
    .interactiveDismissDisabled(busy || edits != nil)
    .alert(
      String(
        localized: "capture.discard_title", defaultValue: "Discard unsaved changes?",
        table: "Localizable", bundle: MobileL10n.bundle),
      isPresented: Binding(get: { leave != nil }, set: { if !$0 { leave = nil } }),
      presenting: leave
    ) { action in
      if case .decline = action {
        Button(comparison == nil ? Copy.dismiss : Copy.keep, role: .destructive) { perform(action) }
      } else {
        Button(Copy.discard, role: .destructive) { perform(action) }
      }
      Button(Copy.cancel, role: .cancel) {}
    }
  }

  private func editor(pinActions: Bool) -> some View {
    ScrollViewReader { scroll in
      List {
        if let receipt = session.receipt {
          savedTasks(receipt)
        }
        #if DEBUG
          if current && phase != .ready {
            MobileDecisionStatus(
              phase: phase,
              dismissing: store.sharedReviewItems.first { $0.card.id == selected.id }?.dismissing == true,
              submit: submit
            )
            .id("status")
          }
        #endif
        if let notice {
          Label(notice, systemImage: "info.circle").id("notice")
        }
        if !current && !busy && notice == nil {
          Section {
            if let latest {
              Label(Copy.updated, systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.tint)
              Text(verbatim: latest.title).font(.headline)
              Text(verbatim: latest.reason)
              if let merged = edits?.recovery(for: latest) {
                Button(Copy.carry) { select(latest, recovered: merged.value) }
              }
              Button(Copy.latest) { select(latest) }
            } else {
              Text(Copy.stale)
            }
          }
          .id("revision")
        }
        if let displayed = draft {
          let revision = selected.id
          let binding = Binding(
            get: { selected.id == revision ? draft ?? displayed : displayed },
            set: { if selected.id == revision && editable && !busy { draft = $0 } })
          MobileSuggestionFields(
            proposal: binding, card: selected, lists: store.lists?.lists ?? [],
            timeZone: store.logicalTimeZone, logicalDay: store.logicalTodayString, readOnly: !editable,
            reminders: reminders)
        } else if case .deadline(let change) = selected.action {
          MobileSuggestionDeadline(card: selected, change: change, lists: store.lists?.lists ?? [])
        }
        if let comparison, editable {
          MobileSuggestionComparison(match: comparison, lists: store.lists?.lists ?? [])
        }
        if let failure {
          Text(verbatim: failure).foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue)).id(
            "error")
        }
        if editable && !pinActions {
          Section { actions }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets())
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if editable && pinActions {
          actions
            .padding(.horizontal, LorvexDesign.Spacing.l)
            .padding(.vertical, LorvexDesign.Spacing.s)
            .background(.bar)
        }
      }
      #if os(iOS)
        .listStyle(.insetGrouped)
        .listSectionSpacing(LorvexDesign.Spacing.l)
      #endif
      .contentMargins(.top, LorvexDesign.Spacing.m, for: .scrollContent)
      .scrollDismissesKeyboard(.interactively)
      .id(selected.id)
      .onChange(of: latest?.id) { if !busy { scroll.scrollTo("revision", anchor: .top) } }
      #if DEBUG
        .onChange(of: store.recoveredSuggestions[selected.id]) { _, result in
          guard !busy, let result else { return }
          switch result {
          case .resolved:
            if let next = cards.first { select(next) } else { dismiss() }
          case .addedElsewhere, .dismissedElsewhere, .withdrawn:
            if let latest { select(latest) }
            notice =
              result == .addedElsewhere
              ? Copy.addedElsewhere : result == .dismissedElsewhere ? Copy.dismissedElsewhere : Copy.withdrawn
          default: break
          }
        }
        .onChange(of: phase) { scroll.scrollTo("status", anchor: .top) }
      #endif
      .onChange(of: notice) { if notice != nil { scroll.scrollTo("notice", anchor: .top) } }
      .onChange(of: failure) { if failure != nil { scroll.scrollTo("error") } }
      .onChange(of: draft) { old, new in
        guard old != nil, new != nil else { return }
        failure = nil
        comparison = edits == nil ? selected.match : nil
      }
    }
  }

  private func savedTasks(_ receipt: MobileCaptureReceipt) -> some View {
    Section {
      Button {
        request(.openSaved)
      } label: {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            Text(verbatim: receipt.title).font(.subheadline.weight(.medium)).lineLimit(2)
            if let detail = receipt.detail(on: store.logicalTodayString) {
              Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.tertiary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint(MobileCaptureReceipt.open)
      .accessibilityIdentifier("suggestions.saved")
    }
  }

  private var actions: some View {
    let stacked = size.isAccessibilitySize
    let layout =
      stacked
      ? AnyLayout(VStackLayout(spacing: LorvexDesign.Spacing.s))
      : AnyLayout(HStackLayout(spacing: LorvexDesign.Spacing.m))
    return layout {
      Button {
        request(.decline)
      } label: {
        Text(comparison == nil ? Copy.dismiss : Copy.keep)
          .frame(minWidth: 88, maxWidth: draft == nil && !stacked ? nil : .infinity, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .foregroundStyle(.primary)
      .accessibilityIdentifier("suggestions.dismiss")
      Button {
        submit(.decide(decision))
      } label: {
        HStack {
          if busy { ProgressView() }
          Text(actionTitle).frame(maxWidth: .infinity)
        }
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(
        draft?.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true
          || !reminders.problems.isEmpty
      )
      .accessibilityIdentifier("suggestions.accept")
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private var actionTitle: String {
    if draft == nil { return Copy.apply }
    return comparison == nil ? Copy.add : Copy.separate
  }

  private var decision: TaskSuggestionDecision {
    if draft == nil { return .applyDeadline }
    if let comparison { return .addSeparately(edits?.value, confirming: comparison) }
    if let edits { return .edited(edits.value) }
    return .accept
  }

  private func request(_ action: Leave) {
    if case .switchTo(let card) = action, card.id == selected.id { return }
    if edits != nil { leave = action } else { perform(action) }
  }

  private func perform(_ action: Leave) {
    switch action {
    case .close: dismiss()
    case .openSaved:
      session.openOnDismiss = true
      dismiss()
    case .switchTo(let card): select(card)
    case .decline: submit(.decide(.dismiss))
    }
  }

  private func select(_ card: TaskSuggestion, recovered: TaskProposal? = nil) {
    notice = nil
    selected = card
    draft = recovered ?? card.proposal
    comparison = recovered == nil ? card.match : nil
    failure = nil
  }

  private func submit(_ action: MobileSuggestionAction) {
    guard current, !busy else { return }
    let nextID = cards.drop(while: { $0.id != selected.id }).dropFirst().first?.reviewID
    busy = true
    failure = nil
    Task {
      let outcome = await store.reviewSuggestion(selected, action: action)
      busy = false
      switch outcome {
      case .added, .resolved:
        if case .added(let task) = outcome {
          session.record(task, lists: store.lists?.lists ?? [])
        }
        if let next = cards.first(where: { $0.reviewID == nextID }) ?? cards.first {
          select(next)
        } else {
          dismiss()
        }
      #if DEBUG
        case .updated:
          if case .cancel = action, let latest {
            select(latest, recovered: draft)
          } else if let next = latest ?? cards.first {
            select(next)
          } else {
            dismiss()
          }
        case .waiting:
          if let latest { select(latest) }
        case .addedElsewhere, .dismissedElsewhere, .withdrawn:
          if let latest { select(latest) }
          notice =
            outcome == .addedElsewhere
            ? Copy.addedElsewhere : outcome == .dismissedElsewhere ? Copy.dismissedElsewhere : Copy.withdrawn
      #endif
      case .stale:
        if current { failure = Copy.stale }
        #if DEBUG
          if let latest, store.sharedReviewItems.contains(where: { $0.card.id == latest.id && $0.phase == .savedEdits })
          {
            select(latest)
          }
        #endif
      case .compare(let match):
        // A retry can return from the queued copy to the original. Keep
        // the edited draft visible and send it with explicit confirmation.
        if let latest { selected = latest }
        comparison = match
      case .failed(let message): failure = message
      }
    }
  }
}

#if DEBUG
  private struct MobileDecisionStatus: View {
    private typealias Copy = MobileSuggestionCopy
    let phase: SharedSuggestionReview.Phase
    let dismissing: Bool
    let submit: (MobileSuggestionAction) -> Void
    @State private var discard = false

    var body: some View {
      Section {
        if phase == .savedEdits {
          Label(Copy.savedEdits, systemImage: "doc.on.doc")
          Button(Copy.discard, role: .destructive) { discard = true }
            .confirmationDialog(Copy.edits, isPresented: $discard, titleVisibility: .visible) {
              Button(Copy.discard, role: .destructive) { submit(.discardEdits) }
              Button(Copy.cancel, role: .cancel) {}
            }
        } else {
          LabeledContent {
            Text(dismissing ? Copy.dismiss : Copy.add)
          } label: {
            Label(phase == .queued ? Copy.queued : Copy.confirming, systemImage: "icloud").font(.headline)
          }
          .accessibilityIdentifier("suggestions.status")
          HStack {
            if phase == .queued {
              Button(Copy.cancel) { submit(.cancel) }
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
                .accessibilityIdentifier("suggestions.cancel")
            }
            Spacer()
            Button(Copy.retry) { submit(.retry) }
              .buttonStyle(.borderedProminent)
              .controlSize(.large)
              .accessibilityIdentifier("suggestions.retry")
          }
        }
      }
    }
  }
#endif
