import LorvexCore
import SwiftUI

/// The menu bar panel (a `.window`-style `MenuBarExtra`): the day at a glance
/// and the week ahead. The date with a Today / Next 7 Days switch, one
/// sentence of facts, and a one-line quick-add stay put; under them a
/// scrolling body that grows with its content up to ``bodyMaxHeight``.
///
/// Today reads the same ``LorvexCalmToday`` and the same schedule as the Today
/// workspace, without the workspace's search filter, so the two never
/// disagree about the day (``MenuBarTodayContent``): the lead task set
/// larger, then what is still ahead on the clock, the tasks without a time,
/// the habits (checked in from their rings), and how much is done. Next 7
/// Days is the agenda of the seven days after today (``LorvexAgendaDay``).
/// A task or an event clicked in either opens in the main window. The panel
/// advances with the clock while it is open.
struct MenuBarStatusView: View {
  @Bindable var store: AppStore
  @Environment(\.openWindow) private var openWindow
  @Environment(\.undoManager) private var undoManager
  /// Claimed when the panel opens so the user can type a capture immediately.
  @FocusState private var quickAddFocused: Bool
  /// The menu-bar capture's own draft, so half-typed text here never bleeds
  /// into a capture field in the main window.
  @State private var corrections = MacCaptureChoices()
  @State private var keepsOriginalTitle = false
  @State private var captureSubmission = 0
  @State private var quickAddText: String
  @State private var schedule: MenuBarSchedule?
  @State private var retry = 0
  /// The scope the panel last showed, kept across openings.
  @AppStorage("menubar.scope") private var scope: MenuBarScope = .today

  /// The tallest the scrolling body grows before it scrolls, which keeps the
  /// whole panel near 600pt.
  private static let bodyMaxHeight: CGFloat = 440

  /// `initialQuickAdd` opens the panel with a capture line already typed; the
  /// preview tour uses it to capture the recognized-details state.
  init(store: AppStore, initialQuickAdd: String = "", initialSchedule: MenuBarSchedule? = nil) {
    _schedule = State(initialValue: initialSchedule)
    self.store = store
    _quickAddText = State(initialValue: initialQuickAdd)
  }

  var body: some View {
    TimelineView(.everyMinute) { _ in
      let nowMinutes = store.nowMinutesInProductDay
      let now = store.todayInstant()
      let key = MenuBarSchedule.Key(store, retry: retry)
      let current = schedule?.covers(key) == true ? schedule : nil
      let page = store.calmToday(nowMinutes: nowMinutes, events: current?.today ?? [], now: now)
      panel(page, schedule: current, nowMinutes: nowMinutes, now: now)
        .task(id: key) {
          let updated = await MenuBarSchedule.read(key, store: store, previous: current)
          guard !Task.isCancelled, key == MenuBarSchedule.Key(store, retry: retry) else { return }
          schedule = updated
        }
    }
    .frame(width: 340)
    .tint(.accentColor)
    .task {
      quickAddFocused = false
      await Task.yield()
      quickAddFocused = true
      async let doneCount: Void = store.loadDoneTodayCount()
      async let hours = store.loadWorkdayWindow()
      _ = await (doneCount, hours)
    }
    .onChange(of: store.today) {
      Task { await store.loadDoneTodayCount() }
    }
    .onChange(of: store.taskDataGeneration) {
      Task { await store.loadDoneTodayCount() }
    }
    .onDisappear { schedule = nil }
  }

  private func panel(_ page: LorvexCalmToday, schedule: MenuBarSchedule?, nowMinutes: Int?, now: Date) -> some View {
    let weekDays = schedule?.week ?? []
    // A free week has nothing to list: the headline above already says so.
    // Nor does a day that has not been read, unless reading it failed.
    let showsBody =
      switch scope {
      case .today: store.todayStorage.holdsDay || store.todayLoadFailureState() != nil
      case .week: !weekDays.isEmpty
      }
    return VStack(spacing: 0) {
      header(page, schedule: schedule)
        .padding(.horizontal, LorvexDesign.Spacing.m)
        .padding(.top, LorvexDesign.Spacing.m)
        .padding(.bottom, LorvexDesign.Spacing.s)

      quickAdd
        .padding(.horizontal, LorvexDesign.Spacing.m)
        .padding(.bottom, LorvexDesign.Spacing.m)

      if showsBody {
        Divider()

        LorvexScrollView {
          Group {
            switch scope {
            case .today where !store.todayStorage.holdsDay:
              if let failure = store.todayLoadFailureState(style: .inline) {
                LorvexEmptyStatePanel(model: failure)
              }
            case .today:
              MenuBarTodayContent(
                page: page, events: schedule?.today ?? [], logicalDay: store.logicalTodayDateString,
                nowMinutes: nowMinutes, now: now, scheduleReady: schedule?.needsRetry == false,
                habits: store.habits?.habits.filter { !$0.archived }.listed(on: store.logicalTodayDateString) ?? [],
                isOverdue: { store.isOverdue($0) },
                complete: { task in
                  Task { await store.toggleTaskCompletion(task, undoManager: undoManager) }
                },
                open: open,
                openEvent: { event in
                  store.showEventInToday(event)
                  perform(.openMain)
                },
                checkIn: checkIn)
            case .week:
              MenuBarAgendaList(
                days: weekDays,
                todayKey: store.logicalTodayDateString,
                complete: { task in
                  Task { await store.toggleTaskCompletion(task, undoManager: undoManager) }
                },
                open: { task in openRoute(.task(task.id)) },
                openEvent: { event, dayKey in
                  store.showEventInCalendar(event, onDayKey: dayKey)
                  perform(.openMain)
                })
            }
          }
          .padding(LorvexDesign.Spacing.m)
          .reduceMotionAnimation(LorvexDesign.Motion.standard, value: page)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: Self.bodyMaxHeight)
        .fixedSize(horizontal: false, vertical: true)
      }

      Divider()

      footer
        .padding(LorvexDesign.Spacing.s)
    }
  }

  // MARK: - Header

  /// The date, the scope switch, and a sentence about what the scope shows:
  /// today's facts, or what the next seven days hold.
  private func header(_ page: LorvexCalmToday, schedule: MenuBarSchedule?) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      dateAndScope
      // Days that have not been read get no sentence: it would call them free.
      if let schedule, schedule.needsRetry {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Text(
            String(
              localized: "menubar.schedule.partial", defaultValue: "The schedule may be incomplete.",
              table: "Localizable", bundle: LorvexL10n.bundle)
          )
          .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          Button(
            String(
              localized: "common.try_again", defaultValue: "Try Again",
              table: "Localizable", bundle: LorvexL10n.bundle)
          ) { retry &+= 1 }
          .buttonStyle(.link)
          .fixedSize()
        }
      } else if let schedule, scope == .week || store.todayStorage.holdsDay {
        Text(headline(page, weekDays: schedule.week), serifVoice: .panelSentence)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("menubar.headline")
      } else if schedule == nil {
        ProgressView().controlSize(.small)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// The date beside the scope switch. The switch keeps the width its labels
  /// need, and a translated "Next 7 Days" can take more than half the panel,
  /// so the date has three forms and the first that fits is shown: the
  /// spelled-out date, its short form, and the spelled-out date above the
  /// switch.
  private var dateAndScope: some View {
    let day = store.logicalTodayDateString
    return ViewThatFits(in: .horizontal) {
      HStack(alignment: .center, spacing: LorvexDesign.Spacing.s) {
        dateLabel(TodayCalmCopy.dateLine(logicalDay: day))
        Spacer(minLength: 0)
        scopePicker
      }
      HStack(alignment: .center, spacing: LorvexDesign.Spacing.s) {
        dateLabel(TodayCalmCopy.shortDateLine(logicalDay: day))
        Spacer(minLength: 0)
        scopePicker
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        dateLabel(TodayCalmCopy.dateLine(logicalDay: day))
        scopePicker
      }
    }
  }

  private func dateLabel(_ text: String) -> some View {
    Text(text)
      .font(LorvexDesign.Typography.pageLabel)
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .accessibilityIdentifier("menubar.date")
  }

  private var scopePicker: some View {
    Picker(MenuBarScope.pickerLabel, selection: $scope) {
      // One segment per scope, written out rather than a `ForEach`: the date
      // row builds this picker in each of its `ViewThatFits` candidates, and a
      // `ForEach` closure SwiftUI runs for a candidate it has not chosen can
      // trap off the main thread.
      Text(MenuBarScope.today.title).tag(MenuBarScope.today)
      Text(MenuBarScope.week.title).tag(MenuBarScope.week)
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .controlSize(.small)
    .fixedSize()
    .accessibilityIdentifier("menubar.scope")
  }

  private func headline(_ page: LorvexCalmToday, weekDays: [LorvexAgendaDay]) -> String {
    switch scope {
    case .today:
      return TodayCalmCopy.sentence(page.facts)
    case .week:
      // An event spanning several days appears under each; count it once.
      let events = Set(weekDays.flatMap { $0.events.map(\.id) }).count
      return TodayCalmCopy.weekSentence(tasks: weekDays.reduce(0) { $0 + $1.tasks.count }, events: events)
    }
  }

  // MARK: - Quick add

  /// One field: type a line and press Return to capture a task into the inbox.
  /// The line may carry details ("Call mom tomorrow 5pm"); once one is
  /// recognized, the words it will become show under the field, as in the
  /// main window's quick-add rows. No notes field and no separate button — the
  /// lightest possible capture.
  private var quickAdd: some View {
    let reading = store.captureReading(quickAddText, corrections: corrections, keepOriginalTitle: keepsOriginalTitle)
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "plus.circle.fill")
          .foregroundStyle(.tint)
          .accessibilityHidden(true)
        TextField(
          String(
            localized: "menubar.quick_add", defaultValue: "Add a task, then press Return",
            table: "Localizable",
            bundle: LorvexL10n.bundle),
          text: $quickAddText
        )
        .textFieldStyle(.plain)
        .font(LorvexDesign.Typography.secondaryText)
        .focused($quickAddFocused)
        .onSubmit { submitQuickAdd() }
        .lorvexSingleLine($quickAddText)
        .onChange(of: quickAddText) { _, text in
          corrections.retainMatches(in: reading.original)
          if text.trimmedNilIfEmpty == nil { keepsOriginalTitle = false; corrections = .init() }
        }
        .accessibilityIdentifier("menubar.quickAdd")
      }
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.sm)
      .background(.quaternary.opacity(0.5), in: Capsule())

      if quickAddText.trimmedNilIfEmpty != nil {
        QuickAddCaptureOptions(reading: reading, corrections: $corrections, keepsOriginalTitle: $keepsOriginalTitle)
          .padding(.horizontal, LorvexDesign.Spacing.s)
          .transition(.opacity)
      }
    }
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: reading.hasDetails)
  }

  /// Capture the typed line (like the command palette), then clear the field.
  private func submitQuickAdd() {
    let line = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty else { return }
    let keep = keepsOriginalTitle
    let edits = corrections
    corrections = .init()
    captureSubmission += 1
    let attempt = captureSubmission
    keepsOriginalTitle = false
    quickAddText = ""
    Task {
      let created = await store.captureLine(line, keepOriginalTitle: keep, corrections: edits)
      if !created, captureSubmission == attempt, quickAddText.isEmpty {
        corrections = edits
        keepsOriginalTitle = keep
        quickAddText = line
      }
    }
  }

  // MARK: - Habits

  /// A ring tap: a single check-in habit toggles today; a habit counted
  /// several times a day adds one until it meets its target, and is cleared
  /// only from the Habits workspace, so a stray click never wipes a day.
  private func checkIn(_ habit: LorvexHabit) {
    Task {
      switch LorvexHabitCheckIn.action(for: habit) {
      case .complete: await store.completeHabit(habit)
      case .uncomplete: await store.uncompleteHabit(habit)
      case .addOne: await store.adjustHabitCompletion(habit, delta: 1)
      case .none: break
      }
    }
  }

  // MARK: - Footer

  private var footer: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Button {
        perform(.openMain)
      } label: {
        Label(
          String(
            localized: "menubar.action.open_app", defaultValue: "Open Lorvex", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "arrow.up.forward.app")
      }
      .buttonStyle(.borderless)

      Spacer(minLength: 0)

      footerIcon(.quit, "power")
    }
  }

  private func footerIcon(_ action: MenuBarStatusAction, _ systemImage: String) -> some View {
    Button {
      perform(action)
    } label: {
      Image(systemName: systemImage)
        .frame(width: 18, height: 18)
    }
    .buttonStyle(.borderless)
    .foregroundStyle(.secondary)
    .help(action.title)
    .accessibilityLabel(action.title)
    .accessibilityIdentifier("menubar.action.\(action)")
  }

  // MARK: - Opening the app

  /// Show the task in the Today workspace of the main window.
  private func open(_ task: LorvexTask) {
    store.selection = .today
    store.selectOnlyTodayTask(task.id)
    perform(.openMain)
  }

  /// Show a task that is not on today's list where it lives: the Tasks
  /// workspace with its detail loaded.
  private func openRoute(_ route: LorvexDeepLinkRoute) {
    Task { await store.openDeepLinkRoute(route) }
    perform(.openMain)
  }

  private func perform(_ action: MenuBarStatusAction) {
    LorvexCommandDispatcher(
      store: store,
      openWindow: { windowID in openWindow(windowID) },
      activateApplication: { NSApp.activate() },
      terminateApplication: { NSApplication.shared.terminate(nil) }
    )
    .perform(action.commandAction)
  }
}

/// What the menu bar panel's body shows: today, or the seven days after it.
enum MenuBarScope: String, CaseIterable, Identifiable {
  case today
  case week

  var id: String { rawValue }

  var title: String {
    switch self {
    case .today:
      String(localized: "menubar.scope.today", defaultValue: "Today", table: "Localizable", bundle: LorvexL10n.bundle)
    case .week:
      String(
        localized: "menubar.scope.week", defaultValue: "Next 7 Days", table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }

  static var pickerLabel: String {
    String(localized: "menubar.scope.label", defaultValue: "Show", table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
