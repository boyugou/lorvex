import LorvexCore
import SwiftUI

/// The day drawn to its clock: suggested times with their Use and Dismiss
/// controls while the user decides on them, then the day's calendar events and
/// timed tasks in one timeline (``MobileTodayScheduleTimelineSection``),
/// headed "Current Schedule" while a suggestion sits above it. Tasks without a
/// time stay in the Today list only; while today has tasks and none of them is
/// timed, a line says so. iPad keeps the schedule beside Today as a standing
/// pane with its own "Schedule" label and the ⋯ menu
/// (``MobileTodayScheduleMenu``); iPhone shows it in
/// ``MobileTodayScheduleSheet``, which carries the label as its title and the
/// menu in its toolbar.
struct MobileTodayScheduleList: View {
  @Bindable var store: MobileStore
  /// The pane draws the "Schedule" label with the menu beside it; the sheet
  /// leaves both to its navigation bar.
  var showsHeader = true
  @State private var planning = false
  @State private var comparing = false
  /// Rows are under the pane's header, which then needs a ground of its own.
  /// At rest the page's wash runs behind it without an edge.
  @State private var rowsUnderHeader = false
  let openTask: (LorvexTask) -> Void
  var openEvent: (CalendarTimelineEvent) -> Void = { _ in }

  var body: some View {
    // Per-minute so the now row and a running time follow the clock without a
    // reload, as the Today list beside it does.
    TimelineView(.everyMinute) { _ in
      let rows = store.todaySchedule
      let drawsRows = rows.contains { $0.kind != .now }
      List {
        Group {
          if let proposal = store.proposedDayTimes {
            MobileTodaySuggestedTimesRows(store: store, proposal: proposal, dayRows: rows, openTask: openTask) {
              planning = true
            }
          } else if !unfinished.isEmpty {
            suggestTimes
          }
          if drawsRows {
            if store.proposedDayTimes != nil {
              Button {
                comparing.toggle()
              } label: {
                HStack {
                  LorvexPageLabel(MobileTodayCalmCopy.currentScheduleTitle)
                  Spacer()
                  MobileFoldChevron(isExpanded: comparing)
                }
                .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .lorvexFoldState(isExpanded: comparing)
              .accessibilityIdentifier("today.suggestion.compare")
              .listRowSeparator(.visible, edges: .top)
            }
            if store.proposedDayTimes == nil || comparing {
              MobileTodayScheduleTimelineSection(
                store: store, items: rows, openTask: openTask, openEvent: openEvent)
            }
          }
          if store.proposedDayTimes == nil, unfinished.isEmpty, !drawsRows {
            Text(MobileTodayCalmCopy.scheduleEmpty)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
              .padding(.vertical, LorvexDesign.Spacing.xs)
              .accessibilityIdentifier("today.schedule.hint")
          }
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(
          EdgeInsets(
            top: 1, leading: LorvexDesign.Spacing.s, bottom: 1, trailing: LorvexDesign.Spacing.s))
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      .accessibilityIdentifier("today.schedule")
      .onScrollGeometryChange(for: Bool.self) { page in
        page.contentOffset.y + page.contentInsets.top > 1
      } action: { _, isUnder in
        rowsUnderHeader = isUnder
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        if showsHeader {
          header
            .padding(.horizontal, LorvexDesign.Spacing.s)
            .background(rowsUnderHeader ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.clear))
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let proposal = store.proposedDayTimes, proposal.hasSuggestedTimes {
          Button {
            Task { await store.useSuggestedDayTimes() }
          } label: {
            Text(MobileTodayCalmCopy.useSuggestion)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, minHeight: 44)
              .opacity(store.isSavingDayTimes ? 0 : 1)
              .overlay {
                if store.isSavingDayTimes { ProgressView().controlSize(.small) }
              }
          }
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
          .disabled(store.isSavingDayTimes)
          .accessibilityLabel(MobileTodayCalmCopy.useSuggestion)
          .accessibilityIdentifier("today.suggestion.use")
          .padding(.horizontal, LorvexDesign.Spacing.m)
          .padding(.vertical, LorvexDesign.Spacing.s)
          .background(.regularMaterial)
        }
      }
      .modifier(MobileScheduleUndo(store: store, isSheet: !showsHeader))
      .reduceMotionAnimation(LorvexDesign.Motion.quick, value: store.proposedDayTimes)
    }
    .onChange(of: store.proposedDayTimes) { planning = false }
    .onChange(of: store.proposedDayTimes?.date) { comparing = false }
    .sheet(isPresented: $planning) {
      if let proposal = store.proposedDayTimes, let tomorrow = proposal.tomorrowKey {
        MobileReviewTomorrowPlan(
          store: store, dayKey: tomorrow, tasks: proposal.remainderRows,
          suggestedIDs: proposal.suggestedMoveIDs
        ) { chosen, committed in
          await store.moveUnscheduledSuggestionToTomorrow(
            from: proposal,
            selectedIDs: Set(chosen.map(\.id)), onCommitted: committed)
        }
      }
    }
  }

  private var unfinished: [LorvexTask] {
    store.snapshot.today.tasks.filter { $0.status.isActionable && $0.delegation?.state != .assistant }
  }

  private var suggestTimes: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Button {
        Task { await store.suggestDayTimes() }
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Image(systemName: "calendar.badge.clock")
            .accessibilityHidden(true)
          Text(
            store.isSuggestingDayTimes
              ? MobileTodayCalmCopy.suggestingTimes : MobileTodayCalmCopy.suggestTimes
          )
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.tint)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(store.isSuggestingDayTimes || store.isSavingDayTimes)
      .accessibilityIdentifier("today.schedule.suggest")
      if !unfinished.contains(where: { $0.time(on: store.logicalTodayString) != nil }) {
        Text(MobileTodayCalmCopy.scheduleUntimedHint)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("today.schedule.hint")
      }
    }
    .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
    .padding(.bottom, LorvexDesign.Spacing.s)
  }

  private var header: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      if store.proposedDayTimes != nil {
        LorvexPageLabel(MobileTodayCalmCopy.suggestionTitle)
        Spacer(minLength: 0)
        MobileDismissSuggestion(store: store)
          .buttonStyle(.borderless)
          .frame(minHeight: 44)
      } else {
        LorvexPageLabel(MobileTodayCalmCopy.scheduleTitle)
        MobileTodayScheduleMenu(store: store, tapOutset: 12)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
    .padding(.top, LorvexDesign.Spacing.s)
    .padding(.bottom, LorvexDesign.Spacing.xs)
  }
}

/// The schedule's ⋯ menu for clearing existing task times. Clearing asks
/// first because it affects several rows at once.
struct MobileTodayScheduleMenu: View {
  @Bindable var store: MobileStore
  /// How far the tap target reaches past the glyph on every side, without
  /// moving it. A menu in a toolbar leaves this at zero, since the toolbar sizes
  /// its own button; one in a list header, which draws only the glyph, sets it.
  var tapOutset: CGFloat = 0
  @State private var isConfirmingClear = false
  @State private var selectedTimes: DayTimesClear?

  private var isBusy: Bool {
    store.isSuggestingDayTimes || store.isSavingDayTimes
  }

  var body: some View {
    let current = DayTimesClear(today: store.snapshot.today, date: store.logicalTodayString)
    if !current.times.isEmpty {
      Menu {
        Button(role: .destructive) {
          selectedTimes = current
          isConfirmingClear = true
        } label: {
          Label(MobileTodayCalmCopy.clearTimes, systemImage: "xmark.circle")
        }
        .disabled(isBusy)
        .accessibilityIdentifier("today.schedule.clear")
      } label: {
        // The label's padding widens the tap target, and the negative padding
        // outside the menu gives the layout the glyph's own size back.
        Image(systemName: "ellipsis.circle")
          .padding(tapOutset)
          .contentShape(Rectangle())
      }
      .padding(-tapOutset)
      .accessibilityLabel(MobileTodayCalmCopy.scheduleMenuLabel)
      .accessibilityIdentifier("today.schedule.menu")
      .confirmationDialog(
        MobileTodayCalmCopy.clearTimesConfirmTitle, isPresented: $isConfirmingClear,
        titleVisibility: .visible, presenting: selectedTimes
      ) { review in
        Button(MobileTodayCalmCopy.clearTimes, role: .destructive) {
          Task { await store.clearDayTimes(review) }
        }
        Button(MobileTodayCalmCopy.cancel, role: .cancel) {}
      } message: { _ in
        Text(MobileTodayCalmCopy.clearTimesConfirmMessage)
      }
    }
  }
}

/// The root owns expiry. A modal covers its Undo button, including when a
/// task is completed inside the sheet. A standing pane only hosts schedule actions.
private struct MobileScheduleUndo: ViewModifier {
  let store: MobileStore
  let isSheet: Bool
  @State private var id = UUID()
  @Environment(\.scheduleUndoHost) private var undoHost

  func body(content: Content) -> some View {
    let host = MobileScheduleUndoHost(id: id, isSheet: isSheet)
    content
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let offer = store.undoOffer, host.presents(offer) {
          MobileActionBanner(
            message: offer.message, buttonTitle: MobileUndoCopy.undo,
            identifier: "today.schedule.undo", action: { Task { await store.performUndoOffer() } }
          )
          .padding(.horizontal, LorvexDesign.Spacing.m)
          .padding(.vertical, LorvexDesign.Spacing.s)
        }
      }
      .onAppear { undoHost.wrappedValue = host }
      .onDisappear {
        if undoHost.wrappedValue?.id == id { undoHost.wrappedValue = nil }
      }
  }
}

/// Keep the schedule and any comparison alive while inspecting an event or task.
/// Dismissing this sheet discards an unconfirmed draft.
struct MobileTodayScheduleSheet: View {
  @Bindable var store: MobileStore
  @State private var path: [MobileRoute] = []
  @State private var inspectedEvent: CalendarTimelineEvent?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack(path: $path) {
      MobileTodayScheduleList(
        store: store, showsHeader: false,
        openTask: { task in path.append(.task(task.id)) },
        openEvent: { event in
          if event.editable { store.prepareCalendarDraft(for: event) }
          inspectedEvent = event
        }
      )
      .mobileSheetTitle(
        store.proposedDayTimes == nil
          ? MobileTodayCalmCopy.scheduleTitle : MobileTodayCalmCopy.suggestionTitle
      )
      .toolbar {
        if store.proposedDayTimes != nil {
          ToolbarItem(placement: .cancellationAction) {
            MobileDismissSuggestion(store: store)
          }
        } else {
          ToolbarItem(placement: .navigation) {
            MobileTodayScheduleMenu(store: store)
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(MobileTodayCalmCopy.done) { dismiss() }
              .accessibilityIdentifier("today.schedule.done")
          }
        }
      }
      .navigationDestination(for: MobileRoute.self) { route in
        MobileStoreRouteView(route: route, store: store)
          .modifier(MobileScheduleUndo(store: store, isSheet: true))
      }
    }
    .mobileEditorSheetPresentation(
      opensFullHeight: store.proposedDayTimes != nil, expandsForNavigation: !path.isEmpty
    )
    // A task opened in the sheet covers its title, and the title's alert with it.
    .mobileSheetErrorAlert()
    .sheet(item: $inspectedEvent) { event in
      MobileStoreCalendarEventSheet(
        event: event, store: store,
        isPresented: Binding(
          get: { true }, set: { if !$0 { inspectedEvent = nil } }))
    }
  }
}

private struct MobileDismissSuggestion: View {
  let store: MobileStore

  var body: some View {
    Button(MobileL10n.dismiss, role: .cancel) {
      store.dismissSuggestedDayTimes()
    }
    .disabled(store.isSavingDayTimes)
    .accessibilityIdentifier("today.suggestion.dismiss")
  }
}

/// The unplaced count stays above the timeline. Expanding it reveals the
/// tasks and their independent move action. With no placements the remainder
/// is already visible, and there is no empty schedule to confirm.
struct MobileTodaySuggestedTimesRows: View {
  let store: MobileStore
  let proposal: DayTimesProposal
  let dayRows: [LorvexTodayTimelineItem]
  let openTask: (LorvexTask) -> Void
  let planTomorrow: () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var showsRemainder = false

  var body: some View {
    ScheduleTimeProtection(proposal) { keep in
      guard store.proposedDayTimes == proposal else { return }
      store.proposedDayTimes?.keepScheduledTimes(keep)
    }
    .disabled(store.isSavingDayTimes)
    ScheduleTimeRemovals(proposal, label: MobileTodayCalmCopy.clearTimes)
    if !proposal.unscheduled.isEmpty {
      Group {
        if proposal.placesNothing {
          Text(MobileTodayCalmCopy.noTimeLeft(workingHours: proposal.workingHours))
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("today.suggestion.noTimeLeft")
        } else {
          remainderToggle
        }
        if proposal.placesNothing || showsRemainder {
          ForEach(proposal.unscheduled) { task in
            remainderRow(task)
          }
          Button(action: planTomorrow) {
            Label(MobileReviewTomorrowPlan.title, systemImage: "calendar.badge.plus")
              .fixedSize(horizontal: false, vertical: true)
              .frame(minHeight: 44)
          }
          .buttonStyle(.borderless)
          .disabled(store.isSavingDayTimes)
          .accessibilityIdentifier("today.suggestion.moveToTomorrow")
          .listRowSeparator(.visible, edges: .bottom)
        }
      }
      .padding(.horizontal, LorvexTimelineMetrics.horizontalPadding)
    }
    if !proposal.placements.isEmpty {
      LorvexProposedScheduleRows(
        proposal: remainingSchedule, dayRows: dayRows, showsRemainder: false,
        currentLabel: MobileTodayCalmCopy.currentScheduleTitle, suggestionLabel: MobileTodayCalmCopy.suggestionTitle,
        busyLabel: MobileTodayCalmCopy.busy, handoffLabel: MobileTaskDisplayText.delegation, expandedPreview: true,
        openTask: openTask,
        durationLabel: { LorvexDurationFormat.minutes($0) })
    }
  }

  // Earlier events are still available in Current Schedule. A finished
  // meeting no longer competes for space with the work under review.
  private var remainingSchedule: DayTimesProposal {
    guard let now = dayRows.first(where: { $0.kind == .now })?.startMinutes else { return proposal }
    var visible = proposal
    visible.events.removeAll { $0.time.upperBound <= now }
    return visible
  }

  private var remainderToggle: some View {
    Button {
      showsRemainder.toggle()
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Text(MobileTodayCalmCopy.wontFit)
          .font(LorvexDesign.Typography.primaryText.weight(.semibold))
        Text(proposal.unscheduled.count, format: .number)
          .foregroundStyle(.secondary)
        Spacer(minLength: 0)
        MobileFoldChevron(isExpanded: showsRemainder)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .lorvexFoldState(isExpanded: showsRemainder)
    .accessibilityHint(Text(MobileTodayCalmCopy.suggestTimesHelp(workingHours: proposal.workingHours)))
    .accessibilityIdentifier("today.suggestion.remainder")
    .listRowSeparator(.visible, edges: .bottom)
  }

  private func remainderRow(_ task: LorvexTask) -> some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.xxs))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s))
    return Button {
      openTask(task)
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        layout {
          Text(userContent: task.title)
            .font(LorvexDesign.Typography.primaryText)
            .fixedSize(horizontal: false, vertical: true)
          if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
          if let minutes = task.estimatedMinutes, minutes > 0 {
            Text(LorvexDurationFormat.minutes(minutes))
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
          }
        }
        .padding(.vertical, LorvexDesign.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestion.wontFit")
  }
}
