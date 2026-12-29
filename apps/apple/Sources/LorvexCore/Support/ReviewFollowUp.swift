import Foundation
import SwiftUI
#if os(iOS)
  import UIKit
#endif

/// A dated excerpt travels in ordinary task notes, including through sync and export.
struct ReviewBlocker: Identifiable, Hashable {
  let day: String
  let index: Int
  let text: String
  var id: Self { self }

  static func entries(in entry: DailyReviewEntry) -> [Self] {
    (entry.blockers ?? "").split(whereSeparator: \.isNewline)
      .compactMap { String($0).trimmedNilIfEmpty }
      .enumerated().map { Self(day: entry.date, index: $0.offset, text: $0.element) }
  }

  static func tomorrow(after logicalToday: String) -> Date? {
    LorvexDateFormatters.ymdUTCAddingDays(logicalToday, days: 1)
      .flatMap { PlannedDayBridge.storageDate(forLogicalDay: $0) }
  }

  static func nextMonday(after logicalDay: String) -> Date? {
    guard let day = PlannedDayBridge.storageDate(forLogicalDay: logicalDay) else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    var monday = DateComponents()
    monday.weekday = 2
    return calendar.nextDate(after: day, matching: monday, matchingPolicy: .nextTime)
  }

  func draft(title: String, plannedDate: Date) -> TaskCreateDraft? {
    guard let title = title.trimmedNilIfEmpty else { return nil }
    let source = "\(WeekJournalCopy.blockers) · \(day)"
    return TaskCreateDraft(
      title: title, notes: "\(source)\n\(text)",
      plannedDate: PlannedDayBridge.storageDate(forLocalInstant: plannedDate, timeZone: .gmt))
  }
}

/// The first two lines of ordinary task notes identify the journal excerpt,
/// including for tasks created before the week could reopen them.
public struct JournalFollowUpTask: Identifiable, Equatable, Sendable {
  public let id: String
  let title: String
  let plannedDay: String?
  let status: LorvexTask.Status
  let sourceDay: String
  let excerpt: String

  private static let blockerLabels: Set<String> = {
    let bundle = CoreL10n.bundle
    let translated = bundle.localizations.compactMap { language -> String? in
      guard let url = bundle.url(forResource: language, withExtension: "lproj"),
        let localized = Bundle(url: url)
      else { return nil }
      return localized.localizedString(forKey: "review.field.blockers", value: "Blockers", table: nil)
    }
    return Set(translated + ["Blockers", WeekJournalCopy.blockers])
  }()

  static func source(in notes: String) -> (day: String, excerpt: String)? {
    let lines = notes.split(maxSplits: 2, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard lines.count >= 2, !lines[1].isEmpty else { return nil }
    let header = lines[0].components(separatedBy: " · ")
    guard header.count == 2, blockerLabels.contains(header[0]) else { return nil }
    return (header[1], String(lines[1]))
  }
}

enum WeekJournalScope: CaseIterable {
  case all, wins, blockers, learnings

  var title: String {
    switch self {
    case .all: String(localized: "tasks.scope.all", defaultValue: "All", bundle: CoreL10n.bundle)
    case .wins: WeekJournalCopy.wins
    case .blockers: WeekJournalCopy.blockers
    case .learnings: WeekJournalCopy.learnings
    }
  }

  func includes(_ entry: DailyReviewEntry) -> Bool {
    switch self {
    case .all: true
    case .wins: entry.wins.trimmedNilIfEmpty != nil
    case .blockers: entry.blockers.trimmedNilIfEmpty != nil
    case .learnings: entry.learnings.trimmedNilIfEmpty != nil
    }
  }
}

enum WeekJournalCopy {
  static var journal: String {
    String(localized: "review.week.journal", defaultValue: "Weekly journal", bundle: CoreL10n.bundle)
  }
  static var plan: String {
    String(localized: "review.week.plan_step", defaultValue: "Plan a Next Step", bundle: CoreL10n.bundle)
  }
  static var wins: String {
    String(localized: "review.field.wins", defaultValue: "Wins", bundle: CoreL10n.bundle)
  }
  static var blockers: String {
    String(localized: "review.field.blockers", defaultValue: "Blockers", bundle: CoreL10n.bundle)
  }
  static var learnings: String {
    String(localized: "review.field.learnings", defaultValue: "Learnings", bundle: CoreL10n.bundle)
  }
  static var addTask: String {
    String(localized: "review.week.add_task", defaultValue: "Add a Task", bundle: CoreL10n.bundle)
  }
  static var taskTitle: String {
    String(localized: "capture.title.a11y", defaultValue: "Task title", bundle: CoreL10n.bundle)
  }
  static var plannedDate: String {
    String(localized: "task_edit.planned_date", defaultValue: "Planned Date", bundle: CoreL10n.bundle)
  }
  static var openTask: String {
    String(localized: "calendar.task.open", defaultValue: "Open Task", bundle: CoreL10n.bundle)
  }
  static func mood(_ level: Int) -> String {
    String(localized: "review.calm.feel.dot", defaultValue: "Feeling \(level) of 5", bundle: CoreL10n.bundle)
  }
  static func energy(_ level: Int) -> String {
    String(localized: "review.calm.energy.dot", defaultValue: "Energy \(level) of 5", bundle: CoreL10n.bundle)
  }
}

#if os(macOS) || os(iOS)
  #if os(iOS)
    /// The form has one editable title, a date and a short source excerpt.
    /// Let phones and accessibility text keep the system’s full space.
    private struct FollowUpPresentation: ViewModifier {
      @Environment(\.dynamicTypeSize) private var textSize

      private struct TabletForm: PresentationSizing {
        func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
          ProposedViewSize(width: 480, height: 400)
        }
      }

      @ViewBuilder func body(content: Content) -> some View {
        // An iPad sheet can itself have compact horizontal size even on a wide display.
        if UIDevice.current.userInterfaceIdiom == .pad && !textSize.isAccessibilitySize {
          content.presentationSizing(TabletForm())
        } else {
          content
            .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
      }
    }
  #endif

  struct ReviewFollowUpSheet: View {
    let blocker: ReviewBlocker
    let dayLabel: String
    let create: (TaskCreateDraft) async throws -> LorvexTask
    let didCreate: (LorvexTask) -> Void

    let logicalToday: String
    @State var plannedDate: Date
    #if os(macOS)
      @State private var choosingDate = false
    #endif
    @State private var title = ""
    @State private var saving = false
    @State private var failure: String?
    @FocusState private var editing: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
      Group {
        #if os(macOS)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
            editor
            buttons
          }
          .padding(LorvexDesign.Spacing.l)
          .frame(width: 390)
        #else
          LorvexScrollView {
            editor.padding(LorvexDesign.Spacing.cardPadding)
          }
          .scrollDismissesKeyboard(.interactively)
          .safeAreaInset(edge: .bottom, spacing: 0) {
            buttons
              .controlSize(.large)
              .padding(.horizontal, LorvexDesign.Spacing.cardPadding)
              .padding(.vertical, LorvexDesign.Spacing.s)
              .background(.bar)
          }
          .modifier(FollowUpPresentation())
        #endif
      }
      .disabled(saving)
      .interactiveDismissDisabled(saving)
      .onAppear { editing = true }
    }

    private var editor: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        Text(WeekJournalCopy.plan, serifVoice: .pageSentence)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Text(verbatim: WeekJournalCopy.blockers + " · " + dayLabel)
            .font(LorvexDesign.Typography.pageLabel).foregroundStyle(.secondary)
          #if os(macOS)
            LorvexScrollView {
              Text(userContent: blocker.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 100)
            .fixedSize(horizontal: false, vertical: true)
          #else
            Text(userContent: blocker.text).fixedSize(horizontal: false, vertical: true)
          #endif
        }
        .font(LorvexDesign.Typography.secondaryText)
        .padding(.leading, LorvexDesign.Spacing.m)
        .overlay(alignment: .leading) {
          Capsule().fill(LorvexDesign.Palette.Destination.review.opacity(0.55)).frame(width: 3)
        }
        TextField(WeekJournalCopy.taskTitle, text: $title, axis: .vertical)
          .textFieldStyle(.plain)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .lineLimit(1...3)
          .focused($editing)
          .padding(LorvexDesign.Spacing.m)
          .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.m))
          .overlay {
            if editing {
              RoundedRectangle(cornerRadius: LorvexDesign.Radius.m)
                .strokeBorder(LorvexDesign.Palette.Destination.review, lineWidth: 1.5)
                .allowsHitTesting(false)
            }
          }
          .accessibilityIdentifier("review.followup.title")
        #if os(macOS)
          HStack {
            Text(WeekJournalCopy.plannedDate).foregroundStyle(.secondary)
            Spacer()
            LorvexDayButton(date: plannedDate, timeZone: .gmt) { choosingDate = true }
              .background(LorvexDesign.Palette.insetFill, in: Capsule())
              .accessibilityIdentifier("review.followup.date")
              .popover(isPresented: $choosingDate) {
                LorvexMonthPicker(
                  selection: plannedDate,
                  today: PlannedDayBridge.storageDate(forLogicalDay: logicalToday) ?? plannedDate, timeZone: .gmt
                ) { day in
                  plannedDate = day
                  choosingDate = false
                }
                .padding(LorvexDesign.Spacing.cardPadding)
                .fixedSize()
              }
          }
        #else
          // native-picker-editor: iOS calendar for the UTC planning day.
          DatePicker(WeekJournalCopy.plannedDate, selection: $plannedDate, displayedComponents: .date)
            .environment(\.timeZone, .gmt)
            .accessibilityIdentifier("review.followup.date")
        #endif
        if let failure {
          Text(failure).foregroundStyle(.secondary).accessibilityIdentifier("review.followup.error")
        }
      }
    }

    private var buttons: some View {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.m) { actions }.fixedSize(horizontal: true, vertical: false)
        VStack(alignment: .trailing, spacing: LorvexDesign.Spacing.s) { actions }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private var actions: some View {
      Button(ReviewPlanCopy.cancel) { dismiss() }
        .keyboardShortcut(.cancelAction)
        #if os(macOS)
          .buttonStyle(.borderless)
          .foregroundStyle(.secondary)
        #endif
      Button(WeekJournalCopy.addTask, action: submit)
        .keyboardShortcut(.defaultAction)
        #if os(macOS)
          .buttonStyle(LorvexWorkButtonStyle())
        #else
          .buttonStyle(.borderedProminent)
        #endif
        .disabled(title.trimmedNilIfEmpty == nil)
        .accessibilityIdentifier("review.followup.save")
    }

    private func submit() {
      guard !saving, let draft = blocker.draft(title: title, plannedDate: plannedDate) else { return }
      saving = true
      failure = nil
      Task {
        do {
          let task = try await create(draft)
          didCreate(task)
          dismiss()
        } catch {
          failure = UserFacingError.message(for: UserFacingError.classify(error), copy: .standard)
          saving = false
        }
      }
    }
  }
#endif
