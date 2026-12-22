import LorvexCore
import SwiftUI

/// A dated journal entry with the day's records close at hand. AnyLayout keeps
/// the text editor and its selection alive when the context moves below it.
struct DailyReviewForm: View {
  @Bindable var store: AppStore
  let date: String
  var isReadOnly = false
  var returnToWeek: (() -> Void)?
  var onEditorFocusChange: @MainActor @Sendable (Bool) -> Void = { _ in }
  @Environment(\.openWindow) private var openWindow
  @Environment(\.undoManager) private var undoManager
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var focusedField: String?
  @State private var fieldToResume: String?
  @State private var readingSavedEntry: Bool?
  @State private var finishingEdit = false
  @State private var promptVisibility: [Prompt: Bool] = [:]
  @State private var habits: [LorvexHabit] = []
  @State private var calendar: CalendarTimelineSnapshot?
  @State private var tomorrow: LorvexAgendaDay?
  @State private var inspectedTask: TaskEditorSheet.Selection?
  @State private var planningTomorrow = false
  @State private var loadingTomorrow = true
  private typealias Copy = ReviewCalmCopy

  var body: some View {
    // A sheet shows the values `body` last read, so what loads after the page
    // appears is read here and not only in the sheet.
    let agendaTomorrow = groupedTomorrow
    let waitingForTomorrow = loadingTomorrow
    GeometryReader { geometry in
      let dayEvents = events
      let tomorrowWithPlans = tomorrowPreview
      // The writing column must have its final position before any of the
      // independent agenda or habit reads return.
      let page = ReviewPageLayout(width: geometry.size.width, typeSize: dynamicTypeSize)
      let wide = page.wide
      // The scroll bar can appear while writing. Let it use the trailing
      // page margin, without taking a line fragment away from the editor.
      let pageWidth = page.width
      let margin = max(0, (geometry.size.width - pageWidth) / 2)
      let hasContext = wide || !habits.isEmpty || !dayEvents.isEmpty || tomorrowWithPlans != nil
      let layout =
        wide
        ? AnyLayout(HStackLayout(alignment: .top, spacing: LorvexDesign.Spacing.xl))
        : AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.xl))
      LorvexScrollView {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
          header
          Divider()
          layout {
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
              if isReadOnly {
                DailyReviewReadOnlyView(review: storedEntry, actions: storedEntry.map(journalActions))
              } else {
                journal
                if readingEntry == nil { ratings }
              }
              moved
              stillOpen
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if hasContext {
              VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
                if !dayEvents.isEmpty {
                  agenda(
                    LorvexAgendaDay(key: date, events: dayEvents, tasks: []),
                    label: String(localized: SidebarSelection.calendar.macOSLocalizedTitle),
                    identifier: "reviews.daily.calendar")
                }
                habitList
                if let day = tomorrowWithPlans {
                  agenda(day, label: Copy.tomorrowLabel, identifier: "reviews.daily.tomorrow")
                }
              }
              .frame(width: page.contextWidth, alignment: .leading)
              .frame(maxWidth: wide ? nil : .infinity, alignment: .leading)
            }
          }
        }
        .frame(width: pageWidth, alignment: .leading)
        .padding(.vertical, LorvexDesign.Spacing.xl)
        .padding(.leading, margin)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .sheet(
      item: $inspectedTask,
      onDismiss: {
        Task {
          await store.loadDayReviewEvidence(date: date)
          if isReviewingToday { await loadTomorrow() }
        }
      }
    ) { item in TaskEditorSheet(selection: item) }
    .sheet(isPresented: $planningTomorrow) {
      if let key = tomorrowKey {
        ReviewTomorrowPlanSheet(
          dayKey: key,
          tasks: (evidence?.unfinishedTasks ?? []).filter { $0.canMoveToTomorrow(key) },
          agenda: agendaTomorrow, loading: waitingForTomorrow,
          workday: store.workdayWindow,
          retry: {
            await store.loadWorkdayWindow()
            await loadTomorrow()
          }
        ) { tasks, committed in
          await store.arrangeReviewTasks(
            tasks, reviewedOn: date, destination: .day(key), undoManager: undoManager, onCommitted: committed)
        }
      }
    }
    .onChange(of: tomorrowKey) { planningTomorrow = false }
    .reviewPaper()
    .onChange(of: focusedField != nil) { _, focused in onEditorFocusChange(focused) }
    .task(id: store.dayReviewReadKey) {
      if let loaded = await store.loadReviewHabits(date: date), !Task.isCancelled { habits = loaded }
    }
    .task(id: TomorrowReadKey(review: store.dayReviewReadKey, calendarToken: store.calendarTimelineLoadToken)) {
      if isReviewingToday || !isReadOnly { await loadTomorrow() }
    }
    .task { await store.loadWorkdayWindow() }
    .task(id: [UInt64(store.calendarTimelineLoadToken), store.reviewReadGeneration]) {
      if let loaded = try? await store.core.loadCalendarTimeline(from: date, to: date), !Task.isCancelled {
        calendar = loaded
      }
    }
  }

  private struct TomorrowReadKey: Equatable {
    let review: DayReviewReadKey
    let calendarToken: Int
  }

  private var groupedTomorrow: LorvexAgendaDay? {
    guard let tomorrow, tomorrow.key == tomorrowKey else { return nil }
    return tomorrow.groupingDuplicates(store.calendarDuplicateGrouping)
  }

  private var tomorrowPreview: LorvexAgendaDay? {
    isReviewingToday ? groupedTomorrow : nil
  }

  private var isReviewingToday: Bool { date == store.logicalTodayDateString }

  private var tomorrowKey: String? {
    LorvexDateFormatters.ymdUTCAddingDays(store.logicalTodayDateString, days: 1)
  }

  private var evidence: DayReviewSummary? {
    store.dayReviewEvidence.flatMap { $0.date == date ? $0 : nil }
  }

  private var events: [CalendarTimelineEvent] {
    calendar?.groupingDuplicates(store.calendarDuplicateGrouping).eventsOccurring(on: date) ?? []
  }

  private func loadTomorrow() async {
    loadingTomorrow = true
    let loaded = await store.loadTomorrowAgenda()
    guard !Task.isCancelled else { return }
    tomorrow = loaded
    loadingTomorrow = false
  }

  private var header: some View {
    ReviewHeading(date: TodayCalmCopy.dateLine(logicalDay: date), identifier: "reviews.daily.date") {
      if let returnToWeek, let review = store.weeklyReview {
        Button(action: returnToWeek) {
          Label(review.journalRangeLabel(today: store.logicalTodayDateString), systemImage: "chevron.backward")
        }
        .buttonStyle(.link)
        .keyboardShortcut("[", modifiers: .command)
        .accessibilityIdentifier("reviews.daily.backToWeek")
      } else {
        ReviewHeadingLabel(String(localized: SidebarSelection.reviews.macOSLocalizedTitle))
      }
    }
  }

  @ViewBuilder
  private var moved: some View {
    if let summary = evidence, !summary.topCompleted.isEmpty {
      LorvexReviewMovedList(
        label: Copy.movedLabel, tasks: summary.topCompleted,
        hiddenCount: summary.hiddenCompletedCount, moreLine: Copy.moreCount,
        identifier: "reviews.daily.moved",
        expansion: .init(
          period: .day(summary.date), revision: store.taskDataGeneration,
          core: store.core, onError: store.presentUserFacingError), openTask: inspectTask
      )
      .id(summary.date)
    }
  }

  /// The tasks due that day that are not done yet; each row's circle
  /// completes the task, and its title opens its details over this entry.
  @ViewBuilder
  private var stillOpen: some View {
    if let summary = evidence, !summary.unfinishedTasks.isEmpty {
      LorvexReviewTaskList(
        handoffLabel: TaskDisplayText.delegation,
        label: Copy.stillOpenLabel, tasks: summary.unfinishedTasks,
        hiddenCount: 0, previewLimit: 5,
        moreLine: Copy.moreCount, identifier: "reviews.daily.stillOpen",
        detail: { task in
          let deadline = task.reviewDeadline(relativeTo: store.logicalTodayDateString)
          guard let planned = task.plannedDate, let tomorrowKey, planned >= tomorrowKey else { return deadline }
          return [deadline, Copy.plannedFact(planned, tomorrowKey: tomorrowKey)].compactMap { $0 }
            .joined(separator: " · ")
        },
        completion: isReadOnly
          ? nil
          : .init(label: TaskDisplayText.completionToggle(isDone: false)) { id in
            await store.completeTask(id: id, undoManager: undoManager)
          },
        deferral: isReadOnly
          ? nil
          : tomorrowKey.map { key in
            .init(
              tomorrowKey: key, sectionLabel: { _ in ReviewTomorrowPlanSheet.title + "…" }, rowLabel: Copy.moveRow,
              preview: { planningTomorrow = true }
            ) { tasks, destination in
              await store.arrangeReviewTasks(
                tasks, reviewedOn: date, destination: destination, undoManager: undoManager)
            }
          }
      ) { inspectTask($0) }
    }
  }

  /// The habits as they stood on the reviewed day; each row checks the habit
  /// in on that day, so a forgotten check-in can be made up from the review.
  @ViewBuilder
  private var habitList: some View {
    if !habits.isEmpty {
      LorvexReviewHabitList(
        label: Copy.habitsLabel, habits: habits, checkInLabel: Copy.checkIn,
        identifier: "reviews.daily.habits", isEnabled: !isReadOnly, layout: .checklist
      ) { habit in
        guard date == store.selectedReviewDate else { return }
        await store.checkInHabit(habit, on: date)
        if let loaded = await store.loadReviewHabits(date: date), date == store.selectedReviewDate {
          lorvexAnimated(LorvexDesign.Motion.quick) { habits = loaded }
        }
      }
    }
  }

  private func agenda(_ day: LorvexAgendaDay, label: String, identifier: String) -> some View {
    DailyReviewAgenda(
      day: day, title: label, identifier: identifier,
      resolveSource: { await store.calendarEventSource(for: $0) }
    ) { event in
      store.showEventInCalendar(event, onDayKey: day.key)
      openWindow(.main)
    } openTask: {
      inspectTask($0)
    }
  }

  private func inspectTask(_ id: LorvexTask.ID) {
    inspectedTask = .init(id: id, from: store, undoManager: undoManager)
  }

  private var storedEntry: DailyReviewEntry? {
    store.dailyReview.flatMap { $0.date == date ? $0 : nil }
  }

  private var readingEntry: DailyReviewEntry? {
    // Read before anything can return: the page's GeometryReader keeps the
    // state it was built with until a value that was read changes, so on a
    // blank day the first edit would go unnoticed and its save close the editor.
    let reading = readingSavedEntry ?? store.dailyReviewDraftMatchesLoaded
    guard reading, let entry = storedEntry, entry.hasJournalContent else { return nil }
    return entry
  }

  private func journalActions(_ entry: DailyReviewEntry) -> DailyJournalActions {
    DailyJournalActions(
      entry: entry,
      followUp: .init(
        logicalToday: store.logicalTodayDateString,
        history: (store.core, store.taskDataGeneration, store.presentUserFacingError), create: store.createPlannedTask),
      dayLabel: Copy.dayLabel, openTask: inspectTask)
  }

  private var journal: some View {
    let entry = readingEntry
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      HStack {
        Label {
          Text(Copy.reflection)
        } icon: {
          Image(systemName: entry == nil ? "pencil.line" : "book.pages")
            .foregroundStyle(LorvexDesign.Palette.Destination.review)
        }
        .font(LorvexDesign.Typography.detailTitle)
        .accessibilityAddTraits(.isHeader)
        Spacer(minLength: LorvexDesign.Spacing.s)
        if let entry {
          Button(
            String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle)
          ) {
            resumeEditing(entry)
          }
          .accessibilityIdentifier("reviews.daily.editEntry")
        } else {
          if storedEntry != nil, store.dailyReviewDraftMatchesLoaded {
            ViewThatFits(in: .horizontal) {
              Label(Copy.saved, systemImage: "checkmark")
              Image(systemName: "checkmark").accessibilityLabel(Copy.saved)
            }
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.secondary)
          }
          if storedEntry?.hasJournalContent == true || !store.dailyReviewDraftMatchesLoaded {
            Button(
              String(
                localized: "common.done", defaultValue: "Done", table: "Localizable",
                bundle: LorvexL10n.bundle), action: finishEditing
            )
            .disabled(finishingEdit)
            .accessibilityIdentifier("reviews.daily.finishEditing")
          }
        }
      }
      // Keep the first line at the same baseline as Done and Saved appear.
      .buttonBorderShape(.capsule)
      .frame(minHeight: 30)
      if let entry {
        LorvexJournalEntryBody(
          review: entry, feeling: Copy.feelWord, energy: Copy.energyWord,
          actions: journalActions(entry)
        )
        .onAppear { readingSavedEntry = true }
      } else {
        journalFields
          .onAppear {
            if !store.dailyReviewDraftMatchesLoaded { readingSavedEntry = false }
          }
      }
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .background(LorvexDesign.Palette.card, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
    .overlay {
      RoundedRectangle(cornerRadius: LorvexDesign.Radius.card)
        .strokeBorder(
          focusedField == nil ? LorvexDesign.Palette.separator : LorvexDesign.Palette.accent,
          lineWidth: focusedField == nil ? 1 : 1.5
        )
        .allowsHitTesting(false)
    }
  }

  private func resumeEditing(_ entry: DailyReviewEntry) {
    let fields: [(id: String, text: String?)] = [
      ("review.summary", entry.summary), ("review.wins", entry.wins),
      ("review.blockers", entry.blockers), ("review.learnings", entry.learnings),
    ]
    fieldToResume = fields.first { $0.text.trimmedNilIfEmpty != nil }?.id ?? "review.summary"
    promptVisibility = [:]
    readingSavedEntry = false
  }

  private func finishEditing() {
    guard !finishingEdit else { return }
    finishingEdit = true
    Task {
      defer { finishingEdit = false }
      guard store.selectedReviewDate == date else { return }
      await store.flushDailyReviewDraftIfNeeded()
      guard store.selectedReviewDate == date, store.dailyReviewDraftMatchesLoaded,
        storedEntry?.hasJournalContent == true
      else { return }
      focusedField = nil
      readingSavedEntry = true
    }
  }

  private var journalFields: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      editor(
        Copy.notePrompt, label: Copy.reflection, text: $store.dailyReviewSummaryDraft,
        minHeight: 96, id: "review.summary")
      Divider()
      LorvexFlowLayout(spacing: LorvexDesign.Spacing.xs, lineSpacing: LorvexDesign.Spacing.xs, fillsWidth: true) {
        ForEach(Prompt.allCases, id: \.self) { prompt in
          promptButton(prompt)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Copy.moreFields)
      .accessibilityIdentifier("reviews.daily.more")
      let visible = Prompt.allCases.filter(isOpen)
      ForEach(visible, id: \.self) { prompt in
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          if visible.count > 1 {
            Text(prompt.label).font(LorvexDesign.Typography.pageLabel)
          }
          switch prompt {
          case .wins:
            editor(
              Copy.winsPrompt, label: Copy.winsLabel, text: $store.dailyReviewWinsDraft,
              minHeight: 40, id: "review.wins")
          case .blockers:
            editor(
              Copy.blockersPrompt, label: Copy.blockersLabel, text: $store.dailyReviewBlockersDraft,
              minHeight: 40, id: "review.blockers")
          case .learnings:
            editor(
              Copy.learningsPrompt, label: Copy.learningsLabel, text: $store.dailyReviewLearningsDraft,
              minHeight: 40, id: "review.learnings")
          }
        }
        // Keep a loaded field mounted while replacing its last character.
        .onAppear { promptVisibility[prompt] = true }
      }
    }
  }

  private enum Prompt: String, CaseIterable {
    case wins, blockers, learnings

    var label: String {
      switch self {
      case .wins: Copy.winsLabel
      case .blockers: Copy.blockersLabel
      case .learnings: Copy.learningsLabel
      }
    }

    var id: String { "review.\(rawValue)" }
  }

  private func draft(_ prompt: Prompt) -> String {
    switch prompt {
    case .wins: store.dailyReviewWinsDraft
    case .blockers: store.dailyReviewBlockersDraft
    case .learnings: store.dailyReviewLearningsDraft
    }
  }

  private func isOpen(_ prompt: Prompt) -> Bool {
    promptVisibility[prompt] ?? (draft(prompt).trimmedNilIfEmpty != nil)
  }

  private func promptButton(_ prompt: Prompt) -> some View {
    let open = isOpen(prompt)
    let filled = draft(prompt).trimmedNilIfEmpty != nil
    return Button {
      guard store.selectedReviewDate == date else { return }
      readingSavedEntry = false
      fieldToResume = open ? nil : prompt.id
      promptVisibility[prompt] = !open
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: open ? "chevron.down" : (filled ? "text.alignleft" : "plus"))
          .imageScale(.small)
          .frame(width: 14)
        Text(prompt.label)
          .fixedSize(horizontal: false, vertical: true)
      }
      .font(LorvexDesign.Typography.secondaryText)
      .frame(minHeight: 28)
    }
    .buttonStyle(WorkspaceToolbarButtonStyle(selected: open))
    .accessibilityLabel(prompt.label)
    .accessibilityAddTraits(open ? .isSelected : [])
    .accessibilityIdentifier("\(prompt.id).toggle")
  }

  // The first local change owns the editor until Done, even after autosave.
  // The store holds one draft, for the selected day. A form for another day
  // can still hold input for a moment after the selection moved, and its
  // writes are refused.
  private func editableDraft<Value>(_ value: Binding<Value>) -> Binding<Value> {
    Binding(
      get: { value.wrappedValue },
      set: {
        guard store.selectedReviewDate == date else { return }
        readingSavedEntry = false
        value.wrappedValue = $0
      })
  }

  private var ratings: some View {
    JournalRatingLayout(largeText: dynamicTypeSize >= .xxLarge) {
      question(Copy.feelLabel)
      LorvexRatingScale(
        value: editableDraft($store.dailyReviewMood),
        levelLabel: Copy.feelWord, accessibilityLabel: Copy.feelDot,
        identifierPrefix: "review.mood", illustration: .mood)
      Divider()
      question(Copy.energyLabel)
      LorvexRatingScale(
        value: editableDraft($store.dailyReviewEnergy),
        levelLabel: Copy.energyWord, accessibilityLabel: Copy.energyDot,
        identifierPrefix: "review.energy", illustration: .energy)
    }
  }

  private func question(_ label: String) -> some View {
    Text(label)
      .font(LorvexDesign.Typography.primaryEmphasis)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }

  private func editor(
    _ prompt: String, label: String, text: Binding<String>, minHeight: CGFloat, id: String
  ) -> some View {
    LorvexPlainTextEditor(
      text: editableDraft(text), documentID: "\(date)/\(id)",
      placeholder: prompt, minHeight: minHeight,
      fontSize: 15, growsWithContent: true, focusAtEndOnMount: fieldToResume == id,
      onFocusChange: { focused in
        if focused {
          readingSavedEntry = false
          fieldToResume = nil
          focusedField = id
        } else if focusedField == id {
          focusedField = nil
        }
      }
    )
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }
}
