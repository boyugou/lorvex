import Foundation
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexMobile

private let mobileSourcesRoot = URL(fileURLWithPath: #filePath)
  .deletingLastPathComponent()
  .deletingLastPathComponent()
  .deletingLastPathComponent()
  .appending(path: "Sources/LorvexMobile")

private func mobileSource(_ file: String) throws -> String {
  try String(contentsOf: mobileSourcesRoot.appending(path: file), encoding: .utf8)
}

@Suite("Mobile empty states")
struct MobileEmptyStateTests {
  @MainActor
  @Test("the search variant quotes the trimmed query and carries no action")
  func searchVariantQuotesQuery() {
    let state = MobileEmptyState.search(text: "  groceries ")
    #expect(state.icon == "magnifyingglass")
    #expect(state.title.contains("“groceries”"))
    #expect(state.message != nil)
    #expect(state.actionTitle == nil)
  }

  @Test("no view renders ContentUnavailableView.search; the no-results state is MobileEmptyState.search")
  func searchNoMatchRowsAreBounded() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: mobileSourcesRoot.path)
      .filter { $0.hasSuffix(".swift") }
    var offenders: [String] = []
    for file in files {
      if try mobileSource(file).contains("ContentUnavailableView.search(text:") {
        offenders.append(file)
      }
    }
    #expect(offenders.isEmpty, "\(offenders)")
    #expect(try mobileSource("MobileCalendarSearchResults.swift").contains("MobileEmptyState.search(text:"))
  }

  @MainActor
  @Test("The example teaches a real day and duration in every mobile language")
  func firstTaskExamples() throws {
    for language in AppLanguage.selectable.map(\.rawValue) {
      let folder = try #require(MobileL10n.bundle.url(forResource: language, withExtension: "lproj"))
      let bundle = try #require(Bundle(url: folder))
      let line = bundle.localizedString(forKey: "tasks.empty.example", value: nil, table: "Localizable")
      let reading = LorvexCaptureParser.parse(line, lists: [], todayWeekday: 3, languages: [language])
      #expect(reading.plannedDayOffset == 1, "\(language): \(line)")
      #expect(reading.estimatedMinutes == 20, "\(language): \(line)")
      #expect(!reading.title.isEmpty && reading.title != line, "\(language): \(line)")
    }
  }

  @MainActor
  @Test("Trying an example does not save it or change the next capture")
  func dismissExample() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    store.openFirstTaskCapture()
    let offered = store.captureDraft
    #expect(store.isPresentingCapture && offered.canSubmit && !offered.requiresDiscardConfirmation)
    #expect(MobileCaptureDraft(title: offered.title).requiresDiscardConfirmation)
    store.isPresentingCapture = false
    #expect(store.closingCaptureDraft == offered)
    store.openCaptureFromCurrentScope()
    #expect(store.captureDraft == MobileCaptureDraft())
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    #expect(rows.isEmpty)
  }

  @MainActor
  @Test("First capture preserves a destination or notes and protects edited examples")
  func protectExistingDraft() throws {
    let store = MobileStore(core: try makeInMemoryCore())
    var destination = MobileCaptureDraft()
    destination.defaultListID = LorvexPreviewSeedID.appleNativeList
    for draft in [destination, MobileCaptureDraft(notes: "Keep me"), MobileCaptureDraft(title: "Write")] {
      store.captureDraft = draft
      store.openFirstTaskCapture()
      #expect(store.captureDraft == draft)
      store.isPresentingCapture = false
    }
    var modified = MobileCaptureDraft.example
    modified.defaultListID = destination.defaultListID
    #expect(modified.requiresDiscardConfirmation)
    modified = .example
    modified.keepsOriginalTitle = true
    #expect(modified.requiresDiscardConfirmation)
    modified = .example
    modified.title = ""
    #expect(modified == MobileCaptureDraft())
    modified.title = MobileCaptureDraft.example.title
    #expect(modified.requiresDiscardConfirmation)
    modified = .example
    modified.notes = "Chapter three"
    #expect(modified.requiresDiscardConfirmation)
  }

  @MainActor
  @Test("Accepting the example goes through normal capture once")
  func submitExample() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    store.openFirstTaskCapture()
    let expected = store.captureParse(store.captureDraft.title)
    store.openFirstTaskCapture()
    await store.submitCaptureDraft()
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    #expect(rows.map(\.title) == [expected.title])
    #expect(rows.first?.estimatedMinutes == 20)
    #expect(store.captureDraft == MobileCaptureDraft())
  }

  @Test("Scheduled and Priority name what they hold, apart from each other and from the Open lane")
  func smartCollectionScopesHaveTheirOwnEmptyCopy() {
    let open = MobileTaskWorkspaceStatus.open
    let copy = [
      MobileTasksScope.scheduled.emptyTitle, MobileTasksScope.scheduled.emptyMessage,
      MobileTasksScope.priority.emptyTitle, MobileTasksScope.priority.emptyMessage,
    ]
    #expect(copy.allSatisfy { !$0.isEmpty })
    #expect(Set(copy).count == copy.count)
    #expect(!copy.contains(open.emptyTitle))
    #expect(!copy.contains(open.emptyMessage))
  }

  @Test("every other scope shows its status lane's empty copy unchanged")
  func otherScopesShowTheirStatusLaneCopy() {
    let lanes: [(scope: MobileTasksScope, lane: MobileTaskWorkspaceStatus)] = [
      (.all, .open), (.list(LorvexPreviewSeedID.appleNativeList), .open),
      (.someday, .someday), (.completed, .completed), (.cancelled, .cancelled),
    ]
    for (scope, lane) in lanes {
      #expect(scope.baseStatus == lane, "\(scope)")
      #expect(scope.emptyTitle == lane.emptyTitle, "\(scope)")
      #expect(scope.emptyMessage == lane.emptyMessage, "\(scope)")
    }
  }

  @Test("every shipped translation of the Scheduled and Priority copy exists and differs from the Open lane's")
  func smartCollectionCopyIsDistinctInEveryLanguage() throws {
    let keys = [
      "tasks.empty.scheduled.title", "tasks.empty.scheduled.message",
      "tasks.empty.priority.title", "tasks.empty.priority.message",
    ]
    for language in AppLanguage.selectable.map(\.rawValue) {
      let bundle = try #require(
        MobileL10n.bundle.url(forResource: language, withExtension: "lproj")
          .flatMap { Bundle(url: $0) },
        "the Mobile bundle has no \(language).lproj")
      func text(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: nil, table: "Localizable")
      }
      let own = keys.map(text)
      for (key, value) in zip(keys, own) {
        #expect(value != key, "\(language) has no \(key)")
      }
      #expect(Set(own).count == own.count, "\(language) repeats a string across the four keys")
      let open = [text("tasks.empty.open.title"), text("tasks.empty.open.message")]
      #expect(Set(own).isDisjoint(with: open), "\(language) reuses the Open lane's copy")
    }
  }

  @Test("the Tasks list reads its empty copy from the scope, not from the scope's status lane")
  func tasksListReadsTheScopesEmptyCopy() throws {
    let source = try mobileSource("MobileStoreTasksView.swift")
    #expect(source.contains("title: scope.emptyTitle"))
    #expect(source.contains("message: scope.emptyMessage"))
    #expect(!source.contains("baseStatus.empty"))
  }
}

@Suite("Mobile settings sections")
struct MobileSettingsSectionsTests {
  /// Bodies of every `} footer: {` closure in `source`, up to the closure's
  /// closing brace at the section's indentation.
  private func footerBodies(in source: String) -> [String] {
    source.components(separatedBy: "} footer: {").dropFirst().map { chunk in
      chunk.components(separatedBy: "\n    }").first ?? chunk
    }
  }

  @Test("explanatory copy is a section footer, not a secondary-text row in the card")
  func descriptionsLiveInFooters() throws {
    let expectations: [(file: String, marker: String)] = [
      ("MobileSettingsSections.swift", "\"settings.badge.footer\""),
      ("MobileSettingsSections.swift", "\"settings.show_task_notes.footer\""),
      ("MobileSettingsSections.swift", "Text(modeDetail)"),
      ("MobileSettingsSections.swift", "\"settings.sync.delete_cloud.footer\""),
      ("MobileSettingsLanguageSection.swift", "\"settings.language.reopen_note\""),
      ("MobileStoreSettingsCalendarSection.swift", "\"settings.calendar.access.scope_detail\""),
      ("MobileStoreDataExportSection.swift", "\"data_export.description\""),
      ("MobileStoreDataImportSection.swift", "\"data_import.description\""),
      ("MobileStoreLocalDataResetSection.swift", "\"settings.reset_device.footer\""),
    ]
    for expectation in expectations {
      let footers = footerBodies(in: try mobileSource(expectation.file))
      #expect(
        footers.contains { $0.contains(expectation.marker) },
        "\(expectation.file) should render \(expectation.marker) in a footer")
    }
  }

  @Test("the Language group has no header repeating its only row")
  func languageGroupHasNoHeader() throws {
    let source = try mobileSource("MobileSettingsLanguageSection.swift")
    #expect(!source.contains("\"settings.section.language\""))
    #expect(!source.contains("} header: {"))
  }
}
