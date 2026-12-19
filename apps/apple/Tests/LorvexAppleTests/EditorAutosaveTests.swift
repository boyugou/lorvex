#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing
  @testable import LorvexApple

  /// Opt in with LORVEX_EDITOR_BENCH=1, running without parallel test traffic.
  /// Exercise the mounted views, including the quiet interval before a write.
  /// The window is offscreen, with an isolated sample database and preferences.
  @MainActor
  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_EDITOR_BENCH"] == "1"))
  func mountedEditorAutosave() async throws {
    for review in [false, true] {
      let core = try await makeSeededInMemoryCore()
      let suite = "com.lorvex.tests.editor.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let store = AppStore(core: core, defaults: defaults)
      await store.refresh()
      let task = try #require(store.today.tasks.first)
      store.selection = review ? .reviews : .tasks
      if !review {
        store.selectTaskFromList(task.id)
        await store.loadSelectedTaskDetail()
      }
      let root =
        review
        ? AnyView(ReviewsWorkspaceView(store: store, mode: .constant(.daily)))
        : AnyView(TaskDetailView(store: store))
      let window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: review ? 850 : 380, height: 760),
        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      window.contentView = NSHostingView(rootView: root.defaultAppStorage(defaults))
      window.orderBack(nil)
      try await Task.sleep(for: .milliseconds(500))
      let day = store.dailyReviewEditorDate
      func savedText() async throws -> String? {
        if review { return try await core.loadDailyReview(date: day)?.summary }
        return try await core.loadTask(id: task.id).notes
      }
      let before = try await savedText()
      print("[EDITOR] start review=\(review)")
      var draft = ""
      for letter in "Bring the draft to the next call" {
        draft.append(letter)
        if review { store.dailyReviewSummaryDraft = draft } else { store.taskDetailNotes = draft }
        window.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(25))
      }
      print("[EDITOR] end")
      #expect(try await savedText() == before)
      for _ in 0..<50 {
        if try await savedText() == draft { break }
        try await Task.sleep(for: .milliseconds(75))
      }
      #expect(try await savedText() == draft)
    }
  }
#endif
