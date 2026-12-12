import LorvexCore
import SwiftUI

/// A dated entry followed by the day's work, habits and tomorrow's plans.
struct MobileStoreReviewDayPage: View {
  @Bindable var store: MobileStore
  let openEvent: (CalendarTimelineEvent) -> Void
  @FocusState private var focusedField: Field?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var requestedField: Field?
  @State private var nextAutosave: ContinuousClock.Instant?
  /// The active habits as they stood on the reviewed day.
  @State private var dayHabits: (date: String, habits: [LorvexHabit])?
  /// Tomorrow's agenda, loaded only while the review is of today.
  @State private var tomorrow: LorvexAgendaDay?
  @State private var planningDay: String?
  @State private var showsDatePicker = false
  @State private var pickedDate = Date()

  @State private var calendar: CalendarTimelinePresentation?

  private struct CalendarRead: Equatable {
    let date: String
    let revision: UInt64
  }

  private enum Field: String { case summary, wins, blockers, learnings }

  private typealias Copy = MobileReviewCalmCopy

  private struct SectionEditor {
    let field: Field
    let label: String
    let prompt: String
    @Binding var text: String
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        header
        if store.isLoadingDailyReviewDraft {
          MobileSkeletonRows(count: 4)
            .accessibilityIdentifier("mobileReview.loadingDaily")
        } else if store.reviewDraftDate != store.selectedReviewDate {
          Button(String(localized: "mobileCommand.refresh", defaultValue: "Refresh", table: "Localizable",
            bundle: MobileL10n.bundle)) { Task { await store.loadDailyReviewDraft() } }
        } else {
          dailyReviewFields
        }
      }
      .padding(.horizontal, LorvexDesign.Spacing.l)
      .padding(.top, LorvexDesign.Spacing.s)
      .padding(.bottom, LorvexDesign.Spacing.xl)
      .frame(maxWidth: 640, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .mobileReviewScrollAnchor()
    .sheet(isPresented: $showsDatePicker) { datePicker }
    .toolbar {
      if focusedField != nil {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button(String(localized: "common.done", defaultValue: "Done", table: "Localizable", bundle: MobileL10n.bundle)) {
            focusedField = nil
          }
          .accessibilityIdentifier("review.daily.keyboardDone")
        }
      }
    }
    .task(id: store.dailyReviewDraft) {
      let date = store.selectedReviewDate
      guard store.reviewDraftDate == date, store.selectedReviewDayIsEditable,
        !store.dailyReviewDraftMatchesLoaded else { return }
      // Checkpoint the first pause promptly. During sustained typing keep
      // database writes at least a second apart. Explicit saves, focus loss
      // and scene deactivation bypass this limit.
      let clock = ContinuousClock()
      let pause = clock.now.advanced(by: .milliseconds(150))
      try? await clock.sleep(until: max(pause, nextAutosave ?? pause))
      guard !Task.isCancelled, store.selectedReviewDate == date else { return }
      nextAutosave = clock.now.advanced(by: .seconds(1))
      await store.flushDailyReviewDraftIfNeeded()
    }
    .onChange(of: store.dailyReviewDraft.mood) { flush() }
    .onChange(of: store.dailyReviewDraft.energy) { flush() }
    .onChange(of: focusedField) { old, _ in
      if let old {
        if requestedField == old { requestedField = nil }
        flush()
      }
    }
    .onDisappear { flush() }
    .onChange(of: store.selectedReviewDate) {
      nextAutosave = nil
      planningDay = nil
      requestedField = nil
      focusedField = nil
    }
    .onChange(of: store.reviewLinkPresentationID) {
      planningDay = nil
      focusedField = nil
    }
    .task(id: CalendarRead(date: store.selectedReviewDate, revision: store.reviewReadRevision)) {
      let date = store.selectedReviewDate
      let loaded = await store.loadReviewDayCalendar(date: date)
      guard !Task.isCancelled, store.selectedReviewDate == date else { return }
      calendar = loaded
    }
    .onChange(of: store.calendarDuplicateGrouping) { _, mode in calendar?.regroup(mode) }
    .task(id: store.dayReviewReadKey) { await loadPageReads() }
    .sheet(isPresented: Binding(get: { planningDay != nil }, set: { if !$0 { planningDay = nil } })) {
      if let day = planningDay, let key = tomorrowKey, let evidence = store.dayReviewEvidence, evidence.date == day {
        MobileReviewTomorrowPlan(store: store, dayKey: key,
          tasks: evidence.unfinishedTasks.filter { $0.canMoveToTomorrow(key) }) { chosen, committed in
          await store.arrangeReviewTasks(chosen, reviewedOn: day, destination: .day(key), tomorrow: key, onCommitted: committed)
        }
      }
    }
    .accessibilityIdentifier("review.day")
  }

  private var isReviewingToday: Bool {
    store.selectedReviewDate == store.logicalTodayString
  }

  private var tomorrowKey: String? {
    LorvexDateFormatters.ymdUTCAddingDays(store.logicalTodayString, days: 1)
  }

  private func loadPageReads() async {
    let date = store.selectedReviewDate
    if let loaded = await store.loadReviewHabits(date: date), !Task.isCancelled, date == store.selectedReviewDate {
      dayHabits = (date, loaded)
    }
    if date == store.logicalTodayString {
      if let loaded = await store.loadTomorrowAgenda(), !Task.isCancelled { tomorrow = loaded }
    } else {
      tomorrow = nil
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Menu {
        ForEach(store.recentReviewDates, id: \.self) { date in
          Button {
            Task { await store.selectReviewDay(date, forEditing: true) }
          } label: {
            let title = dayChoice(date)
            if date == store.selectedReviewDate {
              Label(title, systemImage: "checkmark")
            } else {
              Text(verbatim: title)
            }
          }
          .accessibilityIdentifier("review.day.choice.\(date)")
        }
        Divider()
        Button {
          focusedField = nil
          pickedDate = LorvexDateFormatters.ymdUTC.date(from: store.selectedReviewDate) ?? pickerToday
          showsDatePicker = true
        } label: {
          Label(dateLabel + "…", systemImage: "calendar")
        }
        .accessibilityIdentifier("review.day.browse")
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Text(MobileTodayCalmCopy.dateLine(logicalDay: store.selectedReviewDate), serifVoice: .pageSentence)
          Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44, alignment: .leading)
      }
      .buttonStyle(.plain)
      .menuOrder(.fixed)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("review.day.date")
      if !isReviewingToday {
        HStack(spacing: LorvexDesign.Spacing.l) {
          if !store.selectedReviewDayIsEditable, store.recentReviewDates.contains(store.selectedReviewDate) {
            Button(String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle)) {
              let date = store.selectedReviewDate
              Task { await store.selectReviewDay(date, forEditing: true) }
            }
            .accessibilityIdentifier("review.day.edit")
          }
          Button(Copy.returnToToday) { Task { await store.returnReviewToToday() } }
            .accessibilityIdentifier("review.day.returnToday")
        }
        .font(LorvexDesign.Typography.secondaryText.weight(.medium))
        .controlSize(.large)
      }
    }
  }

  private var dateLabel: String {
    String(localized: "task_edit.date", defaultValue: "Date", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private var pickerToday: Date {
    LorvexDateFormatters.ymdUTC.date(from: store.logicalTodayString) ?? Date()
  }

  private var datePicker: some View {
    NavigationStack {
      ScrollView {
        // native-picker-editor: browse review days in the floating storage calendar.
        DatePicker(dateLabel, selection: $pickedDate, in: ...pickerToday, displayedComponents: .date)
          .datePickerStyle(.graphical)
          .labelsHidden()
          .environment(\.calendar, LorvexDateFormatters.gregorianCalendar(timeZone: .gmt))
          .environment(\.timeZone, .gmt)
          .padding(.horizontal, LorvexDesign.Spacing.l)
          .accessibilityIdentifier("review.day.picker")
      }
      .mobileSheetTitle(dateLabel)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
            bundle: MobileL10n.bundle)) { showsDatePicker = false }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(MobileTaskFieldCopy.done) {
            showsDatePicker = false
            let selected = LorvexDateFormatters.ymdUTC.string(from: pickedDate)
            Task { await store.selectReviewDay(selected) }
          }
        }
      }
    }
    .mobileCompactEditorSheetPresentation(cardHeight: 460)
  }

  private func dayChoice(_ date: String) -> String {
    let today = store.logicalTodayString
    if date == today { return MobileTab.today.title }
    if date == LorvexDateFormatters.ymdUTCAddingDays(today, days: -1) {
      return LorvexDateFormatters.relativeDays(-1).localizedCapitalized
    }
    return Copy.dayLabel(date)
  }

  @ViewBuilder
  private var dailyReviewFields: some View {
    let editable = store.selectedReviewDayIsEditable
    if editable {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
        journalEditor
        ratingEditor
      }
    } else if let review = store.dailyReview, review.date == store.selectedReviewDate, review.hasJournalContent {
      LorvexJournalEntryBody(review: review, feeling: Copy.feelWord, energy: Copy.energyWord)
    } else if store.reviewDraftDate == store.selectedReviewDate {
      Text(String(localized: "reviews.daily.readonly_empty", defaultValue: "No review was written on this day.",
        table: "Localizable", bundle: MobileL10n.bundle))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("review.day.empty")
    }

    if let day = calendar?.displayed, day.from == store.selectedReviewDate, !day.events.isEmpty {
      MobileReviewDayCalendar(events: day.events, date: day.from, openEvent: openEvent)
        .id(day.from)
    }

    if let summary = store.dayReviewEvidence, summary.date == store.selectedReviewDate, !summary.topCompleted.isEmpty {
      LorvexReviewMovedList(
        label: Copy.movedLabel, tasks: summary.topCompleted,
        hiddenCount: summary.hiddenCompletedCount, moreLine: Copy.moreCount,
        identifier: "review.day.moved",
        expansion: .init(period: .day(summary.date), revision: store.taskWorkspaceRevision,
          core: store.core, onError: store.presentUserFacingError), openTask: { store.openTaskRouteOnCurrentStack($0) })
        .id(summary.date)
    }

    if let summary = store.dayReviewEvidence, summary.date == store.selectedReviewDate, !summary.unfinishedTasks.isEmpty {
      LorvexReviewTaskList(
        label: Copy.stillOpenLabel, tasks: summary.unfinishedTasks,
        hiddenCount: 0, previewLimit: 5,
        moreLine: Copy.moreCount, identifier: "review.day.stillOpen",
        detail: { task in
          let deadline = task.reviewDeadline(relativeTo: store.logicalTodayString)
          guard let planned = task.plannedDate, let tomorrowKey, planned >= tomorrowKey else { return deadline }
          return [deadline, Copy.plannedFact(planned, tomorrowKey: tomorrowKey)].compactMap { $0 }
            .joined(separator: " · ")
        },
        completion: !isReviewingToday ? nil : .init(label: MobileTaskActionCopy.completionToggle(isDone: false)) { id in
          await store.completeTask(id)
        },
        deferral: !isReviewingToday ? nil : tomorrowKey.map { key in
          .init(tomorrowKey: key, sectionLabel: { _ in MobileReviewTomorrowPlan.title + "…" }, rowLabel: Copy.moveRow,
            preview: {
              focusedField = nil
              planningDay = summary.date
            }) { tasks, destination in
            await store.arrangeReviewTasks(tasks, reviewedOn: summary.date, destination: destination, tomorrow: key)
          }
        }
      ) { id in
        store.openTaskRouteOnCurrentStack(id)
      }
    }

    if let dayHabits, dayHabits.date == store.selectedReviewDate, !dayHabits.habits.isEmpty {
      LorvexReviewHabitList(
        label: Copy.habitsLabel, habits: dayHabits.habits, checkInLabel: Copy.checkIn,
        identifier: "review.day.habits", isEnabled: isReviewingToday
      ) { habit in
        let date = store.selectedReviewDate
        await store.checkInHabit(habit, on: date)
        if let loaded = await store.loadReviewHabits(date: date), date == store.selectedReviewDate {
          lorvexAnimated(LorvexDesign.Motion.quick) { self.dayHabits = (date, loaded) }
        }
      }
    }

    if isReviewingToday, let tomorrow, tomorrow.key == tomorrowKey,
      !tomorrow.events.isEmpty || !tomorrow.tasks.isEmpty
    {
      LorvexReviewTomorrow(
        label: Copy.tomorrowLabel, day: tomorrow.groupingDuplicates(store.calendarDuplicateGrouping), emptyLine: Copy.tomorrowEmpty,
        allDay: Copy.allDay, timeRange: MobileTodayCalmCopy.timeRange(start:end:),
        identifier: "review.day.tomorrow", openEvent: openEvent
      ) { id in
        store.openTaskRouteOnCurrentStack(id)
      }
    }
  }

  private var journalEditor: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      HStack {
        Label(Copy.noteLabel, systemImage: "pencil.line")
          .font(LorvexDesign.Typography.sectionHeader)
          .accessibilityAddTraits(.isHeader)
          .layoutPriority(1)
        Spacer(minLength: LorvexDesign.Spacing.s)
        if let entry = store.dailyReview, entry.date == store.selectedReviewDate,
          entry.hasJournalContent, store.dailyReviewDraftMatchesLoaded
        {
          // A save must not push the editor down while the person is typing.
          let saved = String(localized: "reviews.daily.saved", defaultValue: "Saved",
            table: "Localizable", bundle: MobileL10n.bundle)
          ViewThatFits(in: .horizontal) {
            Label(saved, systemImage: "checkmark").fixedSize()
            Image(systemName: "checkmark")
          }
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(saved)
          .accessibilityIdentifier("review.daily.saved")
        }
      }
      note(
        Copy.notePrompt, label: Copy.noteLabel, text: $store.dailyReviewDraft.summary, field: .summary,
        id: "review.daily.summary")
      optionalSections
    }
    .lorvexCard()
    .overlay {
      if focusedField != nil {
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous)
          .strokeBorder(LorvexDesign.Palette.Destination.review, lineWidth: 1.5)
          .allowsHitTesting(false)
      }
    }
  }

  private var optionalSections: some View {
    let sections = [
      SectionEditor(field: .wins, label: Copy.winsLabel, prompt: Copy.winsPrompt, text: $store.dailyReviewDraft.wins),
      SectionEditor(field: .blockers, label: Copy.blockersLabel, prompt: Copy.blockersPrompt, text: $store.dailyReviewDraft.blockers),
      SectionEditor(field: .learnings, label: Copy.learningsLabel, prompt: Copy.learningsPrompt, text: $store.dailyReviewDraft.learnings)
    ]
    let visible = sections.filter { $0.field == focusedField || $0.field == requestedField || $0.text.trimmedNilIfEmpty != nil }
    let available = sections.filter { section in !visible.contains { $0.field == section.field } }

    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      ForEach(visible, id: \.field) { section in
        Divider()
        labeled(section.label) {
          note(section.prompt, label: section.label, text: section.$text, field: section.field,
            id: "review.daily.\(section.field.rawValue)")
            .onAppear {
              if requestedField == section.field { focusedField = section.field }
            }
        }
      }
      if !available.isEmpty {
        Divider()
        LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: 0, fillsWidth: true) {
          ForEach(available, id: \.field) { section in
            Button { requestedField = section.field } label: {
              HStack(spacing: LorvexDesign.Spacing.xs) {
                Image(systemName: "plus").accessibilityHidden(true)
                Text(section.label).fixedSize(horizontal: false, vertical: true)
              }
              .font(LorvexDesign.Typography.secondaryText)
              .frame(minHeight: 44)
              .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("review.daily.add.\(section.field.rawValue)")
          }
        }
      }
    }
  }

  private var ratingEditor: some View {
    let layout = dynamicTypeSize >= .xxLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.s))
      : AnyLayout(HStackLayout(alignment: .top, spacing: LorvexDesign.Spacing.s))
    return layout {
      ratingMenu(Copy.feelLabel, symbol: "face.smiling", tint: LorvexDesign.Palette.mood, value: $store.dailyReviewDraft.mood,
        dotLabel: Copy.feelDot, word: Copy.feelWord, identifier: "review.daily.mood")
      ratingMenu(Copy.energyLabel, symbol: "bolt", tint: LorvexDesign.Palette.energy, value: $store.dailyReviewDraft.energy,
        dotLabel: Copy.energyDot, word: Copy.energyWord, identifier: "review.daily.energy")
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func ratingMenu(
    _ label: String, symbol: String, tint: Color, value: Binding<Int?>,
    dotLabel: @escaping (Int) -> String, word: @escaping (Int) -> String, identifier: String
  ) -> some View {
    let add = String(localized: "common.add", defaultValue: "Add", table: "Localizable", bundle: MobileL10n.bundle)
    let selected = value.wrappedValue
    return Menu {
      ForEach(1...5, id: \.self) { level in
        Button {
          value.wrappedValue = level
        } label: {
          if selected == level {
            Label(word(level), systemImage: "checkmark")
          } else {
            Text(word(level))
          }
        }
        .accessibilityValue(dotLabel(level))
        .accessibilityAddTraits(selected == level ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).\(level)")
      }
      if selected != nil {
        Divider()
        Button {
          value.wrappedValue = nil
        } label: {
          Label(String(localized: "common.clear", defaultValue: "Clear", table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "xmark")
        }
        .accessibilityIdentifier("\(identifier).clear")
      }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: symbol)
          .symbolVariant(selected == nil ? .none : .fill)
          .foregroundStyle(selected == nil ? LorvexDesign.Palette.neutral : tint)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(label).font(LorvexDesign.Typography.tertiaryText).foregroundStyle(.secondary)
          HStack(spacing: LorvexDesign.Spacing.xs) {
            Text(selected.map(word) ?? add)
              .font(LorvexDesign.Typography.primaryEmphasis)
              .foregroundStyle(selected == nil ? Color.accentColor : .primary)
            Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .leading)
      .background(LorvexDesign.Palette.card, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous))
      .contentShape(Rectangle())
    }
    .menuOrder(.fixed)
    .buttonStyle(.plain)
    .accessibilityLabel(label)
    .accessibilityValue(selected.map { [word($0), dotLabel($0)].joined(separator: ", ") } ?? add)
    .accessibilityIdentifier(identifier)
    .sensoryFeedback(.selection, trigger: selected)
  }

  /// A written field keeps its name above it, since its placeholder is gone.
  private func labeled(_ label: String, @ViewBuilder field: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      Text(label)
        .font(LorvexDesign.Typography.pageLabel)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      field()
    }
    .padding(.top, LorvexDesign.Spacing.xs)
  }

  /// One field on the shared journal surface. `prompt` asks the field's question as its
  /// placeholder, and `label` names the field for VoiceOver.
  private func note(
    _ prompt: String, label: String, text: Binding<String>, field: Field, id: String
  ) -> some View {
    TextField(prompt, text: text, axis: .vertical)
      .font(LorvexDesign.Typography.primaryText)
      .lineLimit(field == .summary ? 2...12 : 1...8)
      .frame(minHeight: 44, alignment: .topLeading)
      .focused($focusedField, equals: field)
      .disabled(!store.selectedReviewDayIsEditable)
      .contentShape(Rectangle())
      .accessibilityLabel(label)
      .accessibilityIdentifier(id)
  }

  private func flush() {
    Task { await store.flushDailyReviewDraftIfNeeded() }
  }
}
