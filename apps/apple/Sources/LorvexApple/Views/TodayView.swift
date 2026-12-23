import LorvexCore
import SwiftUI

/// The Today workspace: the day's column and, in a main window wide enough,
/// the day on a time grid in a rail beside it (``TodayPageLayout``).
///
/// This view resolves the layout and owns the window's title, toolbar and
/// loading; ``TodayPage`` draws the page for the layout it is given.
struct TodayView: View {
  @Bindable var store: AppStore
  @Environment(\.undoManager) private var undoManager
  /// The main window's layout, which knows the width right of the sidebar
  /// with the inspector's share included; nil in a Today window of its own.
  @Environment(MainWindowLayout.self) private var windowLayout: MainWindowLayout?
  @Environment(\.controlActiveState) private var controlActiveState
  /// Where the schedule stood in the page's last layout at rest, which the
  /// page keeps while the inspector is open and while it slides out
  /// (``TodayPlacementAtRest``).
  @State private var placementAtRest = TodayPlacementAtRest()

  var body: some View {
    GeometryReader { geometry in
      let slideWidths = inspectorSlideWidths
      let resolved = pageLayout(viewWidth: geometry.size.width, slideWidths: slideWidths)
      let layout = resolved ?? .columnOnly
      TodayPage(store: store, layout: layout, frame: pageFrame(for: layout, widths: slideWidths))
        // The store orders the arrow keys and range selection by the rows the
        // column draws, which depend on where the schedule stands.
        .onChange(of: resolved?.schedulePlacement, initial: true) { _, placement in
          guard let placement else { return }
          store.todaySchedulePlacement = placement
        }
        // Today can be open in the main window and in a window of its own,
        // which place the schedule differently and share the store. The keys
        // go to the key window, so its rows are the ones they follow.
        .onChange(of: controlActiveState) { _, state in
          if state == .key { store.todaySchedulePlacement = layout.schedulePlacement }
        }
    }
    .navigationTitle(String(localized: SidebarSelection.today.macOSLocalizedTitle))
    .toolbar {
      if hasPersonalWork || hasTimedTasks {
        TodayScheduleToolbar(
          canSuggest: hasPersonalWork, canClear: hasTimedTasks,
          workingHours: store.workdayWindow,
          suggest: { Task { await store.suggestDayTimes() } },
          clear: { Task { await store.clearDayTimes(undoManager: undoManager) } }
        )
      }
    }
    .lorvexOpenDestinationActivity(selection: .today, isActive: store.selection == .today)
    // A completion keeps its row in place only while a Today page is on screen.
    .onAppear { store.todayPageAppeared() }
    .onDisappear { store.todayPageDisappeared() }
    .task {
      async let todaySchedule: Void = store.loadTodaySchedule()
      async let doneCount: Void = store.loadDoneTodayCount()
      await store.loadWorkdayWindow()
      _ = await todaySchedule
      _ = await doneCount
    }
    // The Done section lists tasks outside Today's own list, so it reloads
    // whenever task data does, not only when Today's list changes.
    .onChange(of: store.today) {
      Task { await store.loadDoneTodayCount() }
    }
    .onChange(of: store.taskDataGeneration) {
      Task { await store.loadDoneTodayCount() }
    }
  }

  /// The page's layout, or nil before the window has a width to divide.
  ///
  /// A Today window of its own keeps the schedule in the column at any width:
  /// it has no inspector and no event sheet for a rail's blocks to open in.
  ///
  /// The schedule stays where it last stood, in the column or in the rail,
  /// while the inspector is open. On close, use the current window size
  /// immediately so a resize doesn't trigger a second transition.
  ///
  /// - Parameters:
  ///   - viewWidth: the width of the page's pane as laid out now.
  ///   - slideWidths: the pane's widths at the two ends of the inspector's
  ///     slide (``inspectorSlideWidths``).
  private func pageLayout(
    viewWidth: CGFloat, slideWidths: MainWindowLayout.WorkspaceWidths?
  ) -> TodayPageLayout? {
    guard let windowLayout else { return .columnOnly }
    let inspectorOpen = inspectorIsPresented
    let areaWidth: CGFloat
    if let measured = windowLayout.detailAreaWidth {
      areaWidth = measured
    } else if viewWidth > 0 {
      // Before the window reports its width, the page's own width stands in
      // for it, with the share an open inspector has taken added back.
      areaWidth = viewWidth + (inspectorOpen ? MainWindowLayoutMetrics.inspectorIdealWidth : 0)
    } else {
      return nil
    }
    let widthBesideInspector =
      inspectorOpen
      ? windowLayout.workspaceWidthBesideInspector(
        paneWidth: viewWidth,
        showsTask: windowLayout.inspectorShowsTask(selected: store.mainInspectorShowsTask))
      : slideWidths?.besideInspector
    let layout = TodayPageLayout.resolve(
      areaWidth: areaWidth, widthBesideInspector: widthBesideInspector,
      inspectorOpen: inspectorOpen,
      keptPlacement: placementAtRest.placement)
    if !inspectorOpen || placementAtRest.placement == nil {
      placementAtRest.placement = layout.schedulePlacement
    }
    return layout
  }

  /// The widths of the page's pane at the two ends of the main window's
  /// inspector sliding in or out, or nil while the inspector is at rest and
  /// through a slide whose ends are not known ahead.
  private var inspectorSlideWidths: MainWindowLayout.WorkspaceWidths? {
    guard let windowLayout else { return nil }
    return windowLayout.inspectorSlideWidths(
      inspectorOpen: inspectorIsPresented,
      showsTask: windowLayout.inspectorShowsTask(selected: store.mainInspectorShowsTask))
  }

  /// Whether the main window shows its inspector, which follows the
  /// selection only while the inspector is at rest
  /// (``MainWindowLayout/presentsInspector(wanted:)``).
  private var inspectorIsPresented: Bool {
    windowLayout?.presentsInspector(wanted: store.isMainInspectorOpen) ?? false
  }

  /// Where the page's column and rail stand while the inspector slides
  /// between `widths`, or nil where the page has its pane's width.
  private func pageFrame(
    for layout: TodayPageLayout, widths: MainWindowLayout.WorkspaceWidths?
  ) -> TodayPageFrame? {
    guard let widths else { return nil }
    return TodayPageFrame.resolve(layout, widths: widths)
  }

  /// Today holds unfinished tasks, so there is something to suggest times for.
  private var hasPersonalWork: Bool {
    store.today.tasks.contains { $0.status.isActionable && $0.delegation?.state != .assistant }
  }

  private var hasTimedTasks: Bool {
    !DayTimesClear(today: store.today, date: store.logicalTodayDateString).times.isEmpty
  }
}

/// Where Today's schedule stood in the page's last layout at rest, which the
/// page keeps until the main window's inspector starts to close.
///
/// A close records the new placement from the first frame of the slide.
/// A page first laid out with the inspector open has no layout at rest
/// to keep, and records where that first layout put the schedule.
///
/// It is a reference held in the view's state, so what a layout records holds
/// for the very next layout, even one in the same main-actor turn, and
/// recording it lays nothing out again.
@MainActor
private final class TodayPlacementAtRest {
  var placement: TodaySchedulePlacement?
}

/// Today's page drawn for one layout: the selection bar, the column, and the
/// day rail.
///
/// It is a view of its own so that resizing the window, which changes the
/// width ``TodayView`` reads on every frame, redraws the page only when the
/// layout that width resolves to changes.
private struct TodayPage: View {
  @Bindable var store: AppStore
  @Environment(\.undoManager) private var undoManager
  let layout: TodayPageLayout
  /// Where the column and the rail stand while the window's inspector slides
  /// in or out; nil where the page has its pane's width.
  let frame: TodayPageFrame?

  var body: some View {
    VStack(spacing: 0) {
      if store.todaySelectionCount > 1 {
        todaySelectionBar
        Divider()
      }
      TimelineView(.everyMinute) { tick in
        let content = store.todayColumnContent(at: tick.date, placement: layout.schedulePlacement)
        TodayPageRow(frame: frame, layout: layout, railShare: layout.showsRail ? 1 : 0) {
          VStack(spacing: 0) {
            ScrollViewReader { scroll in
              LorvexScrollView {
                if store.todayStorage.holdsDay {
                  mainColumn(content)
                } else if let failure = store.todayLoadFailureState() {
                  LorvexEmptyStatePanel(model: failure)
                    .frame(maxWidth: TodayPageMetrics.columnMaxWidth)
                    .padding(.horizontal, TodayPageMetrics.columnLeadingInset)
                    .padding(.vertical, LorvexDesign.Spacing.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
              .workspaceTaskArrowKeyNavigation(
                store.arrowKeyTaskNavigation(on: .today), proxy: scroll)
            }
            TodayQuickAdd(store: store)
              .padding(.leading, TodayPageMetrics.columnLeadingInset)
              .padding(.trailing, trailingInset)
              .padding(.vertical, LorvexDesign.Spacing.m)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          // On the column alone: a task dropped on the rail takes the time it
          // lands on, which the rail's grid handles itself.
          .dropDestination(for: LorvexTaskRef.self) { refs, _ in
            let ids = refs.droppedTaskIDs
            guard !ids.isEmpty else { return false }
            // One batch write for the whole drop, so the dropped tasks land on
            // today together.
            Task { await store.planTasksForToday(ids: ids, undoManager: undoManager) }
            return true
          }
          if let railWidth = layout.railWidth {
            rail(width: railWidth)
          }
        }
        // With a frame the column has the width the slide ends at from its
        // first frame. Animating to that width would lay the column out
        // again on every frame, so the row moves there at once; the rail
        // fades on its own (`rail(width:)`).
        .transaction { transaction in
          if frame != nil { transaction.animation = nil }
        }
        // The row places the column and the rail past its pane's trailing
        // edge while the inspector slides and a rail the inspector has taken
        // the place of, and the inspector beside the pane is translucent.
        .clipShape(TodayPaneSides())
        .background(alignment: .top) { sky(content.nowMinutes) }
      }
      .cancelSelectedTaskOnDelete(store, on: .today)
      .copySelectedTasksAsText(store, on: .today)
      .selectAllTasksOnCommand(store, on: .today)
    }
    // The schedule moving between the column and the rail reorders the page,
    // and the rail coming or going trades its width with the column; both
    // animate as a whole. Neither happens while the page has a frame.
    .reduceMotionAnimation(
      LorvexDesign.Motion.standard, value: [layout.railWidth != nil, layout.showsRail])
  }

  private var trailingInset: CGFloat {
    layout.schedulePlacement == .besideColumn
      ? TodayPageMetrics.columnTrailingInsetBesideRail : TodayPageMetrics.columnLeadingInset
  }

  /// The day's column. Its rows and its date line, which is Today's title,
  /// stand on the columns of every other page (``WorkspaceTaskColumns``), so
  /// nothing moves sideways when the user switches between pages.
  private func mainColumn(_ content: TodayColumnContent) -> some View {
    TodayColumn(store: store, content: content)
      .padding(.leading, TodayPageMetrics.columnLeadingInset)
      .padding(.trailing, trailingInset)
      .padding(.top, LorvexDesign.Spacing.xl)
      .padding(.bottom, LorvexDesign.Spacing.xl)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The day rail, with a divider on its leading edge.
  ///
  /// It is `width` wide, or narrower, down to the rail's narrowest, where the
  /// page's row gives it less beside an open inspector. While the inspector
  /// stands in the rail's place, the rail stays in the view tree at its own
  /// width and the page's row places it off the page: it is not drawn and
  /// takes no clicks, drops or keyboard focus, and its time axis is where
  /// the person left it when the inspector closes.
  ///
  /// The opacity has an animation of its own, so the rail fades under an
  /// inspector that slides over it while the row keeps it in place.
  private func rail(width: CGFloat) -> some View {
    let isShown = layout.showsRail
    return TodayDayRail(store: store)
      .frame(minWidth: TodayPageMetrics.railMinWidth, idealWidth: width, maxWidth: width)
      .overlay(alignment: .leading) {
        HStack(spacing: 0) {
          Divider()
          Spacer(minLength: 0)
        }
      }
      .reduceMotionFade(opacity: isShown ? 1 : 0)
      .allowsHitTesting(isShown)
      .disabled(!isShown)
      .accessibilityHidden(!isShown)
      .transition(.opacity)
  }

  /// The wash behind the page, under the column and the rail alike. It runs
  /// up under the toolbar to the window's top edge, so the column reads as
  /// part of the window rather than a panel set below a blank band; the
  /// toolbar's controls float over it.
  private func sky(_ nowMinutes: Int?) -> some View {
    LorvexSkyWash(nowMinutes: nowMinutes)
      .frame(height: 320)
      .ignoresSafeArea(edges: .top)
  }

  /// Batch-action bar shown when more than one Today task is selected: the
  /// complete, defer, move, cancel, and reopen actions over the selection.
  private var todaySelectionBar: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      TodaySelectionActionMenu(store: store)
      Button {
        store.setTodaySelection([])
      } label: {
        Label(
          String(
            localized: "common.clear", defaultValue: "Clear", table: "Localizable",
            bundle: LorvexL10n.bundle), systemImage: "xmark.circle")
      }
      .buttonStyle(.bordered)
      .accessibilityIdentifier("today.selection.clear")
      Spacer(minLength: 0)
    }
    .controlSize(.small)
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .accessibilityIdentifier("today.selection.bar")
  }
}

/// Today's column and, beside it, the day rail.
///
/// The rail stands at the row's trailing edge and takes its width from the
/// column, or, where the inspector has taken the rail's place, the column
/// has the whole row and the rail stands past the row's trailing edge. The
/// share of its width the rail takes animates between the two, so where the
/// page follows its pane the column and the rail trade the width smoothly.
/// Beside an open inspector the rail's width follows the row's, so the
/// column keeps its full width as the inspector slides and as a rail the
/// inspector takes the place of leaves (``TodayPageLayout/railWidth(inRow:share:)``).
///
/// While the inspector slides between ends that are known, a frame
/// (``TodayPageFrame``) gives the rail its place and the column its width,
/// whatever the row's own width, so the column's text is not laid out again
/// on each frame of the slide.
private struct TodayPageRow: Layout {
  /// Where the column and the rail stand while the inspector slides; nil
  /// where the row divides its own width.
  let frame: TodayPageFrame?
  /// The page's layout, which gives the rail its width.
  let layout: TodayPageLayout
  /// How much of its width the rail takes from the row: all of it on screen
  /// (1), none where the inspector has taken its place (0).
  var railShare: CGFloat

  var animatableData: CGFloat {
    get { railShare }
    set { railShare = newValue }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard let column = subviews.first else { return }
    let rail = subviews.dropFirst().first
    // A frame places the rail by the width it has without the inspector.
    let railWidth =
      frame == nil ? layout.railWidth(inRow: bounds.width, share: railShare) : layout.railWidth
    let railLeading = rail.map { railLeading(of: $0, width: railWidth, in: bounds) }
    // A rail on its way out of the page fades over the column.
    let columnWidth = frame?.columnWidth ?? (railWidth == nil ? nil : railLeading) ?? bounds.width
    column.place(
      at: bounds.origin,
      proposal: ProposedViewSize(width: max(columnWidth, 0), height: bounds.height))
    if let rail, let railLeading {
      rail.place(
        at: CGPoint(x: bounds.minX + railLeading, y: bounds.minY),
        proposal: ProposedViewSize(width: railWidth, height: bounds.height))
    }
  }

  private func railLeading(of rail: LayoutSubview, width railWidth: CGFloat?, in bounds: CGRect)
    -> CGFloat
  {
    // A rail on its way out of the page is still a subview after the layout
    // has lost its width, and fades where it stood.
    guard let railWidth else {
      return bounds.width
        - rail.sizeThatFits(ProposedViewSize(width: nil, height: bounds.height)).width
    }
    return frame?.railLeading ?? bounds.width - railShare * railWidth
  }
}

/// A clip at a view's leading and trailing edges only, so what the view draws
/// under the toolbar above it stays.
private struct TodayPaneSides: Shape {
  func path(in rect: CGRect) -> Path {
    Path(rect.insetBy(dx: 0, dy: -rect.height - 4_000))
  }
}

/// A Today task row: the shared selectable row wired to Today's selection
/// surface, with the hover Start and Defer controls.
struct TodayTaskRow: View {
  let task: LorvexTask
  @Bindable var store: AppStore
  /// Marks a row whose dependencies are still open. The row stays interactive —
  /// the user may still want to open it or push it to another day — so this is a
  /// warning, not a disabled state.
  var isBlocked = false
  /// See ``LorvexTaskRow/timeLabel``.
  var timeLabel: String? = nil
  /// See ``LorvexTaskRow/timeIsRunning``.
  var timeIsRunning = false
  /// See ``LorvexTaskRow/pushedLabel``.
  var pushedLabel: String? = nil

  var workCue: TodayWorkCue? = nil
  var isFeatured = false

  private var isBatchSelected: Bool {
    store.todaySelectedTaskIDs.contains(task.id)
  }

  var body: some View {
    WorkspaceSelectableTaskRow(
      task: task,
      store: store,
      selectionSurface: .today,
      isBatchSelected: isBatchSelected,
      batchAccessibilityIdentifier: "today.row.batchSelect.\(task.id)",
      toggleBatchSelection: { store.toggleTodayTaskBatchSelection(task.id) },
      openTask: { store.selectOnlyTodayTask(task.id) },
      isBlocked: isBlocked,
      // Today mixes tasks from every list, so each row shows its owning list.
      showsOwningList: true,
      // Starting and deferring are the day's own verbs, one hover away.
      showsTodayActions: true,
      showsRowStart: workCue == nil || task.status == .inProgress,
      timeLabel: timeLabel,
      timeIsRunning: timeIsRunning,
      pushedLabel: pushedLabel, style: isFeatured ? .featured : .row
    ) {
      if let workCue {
        TodayWorkActionLine(store: store, task: task, cue: workCue)
      }
    }
    .environment(\.lorvexTaskRowDay, store.logicalTodayDateString)
  }
}
