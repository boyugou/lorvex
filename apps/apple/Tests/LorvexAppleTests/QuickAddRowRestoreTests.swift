import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@Suite("Inline quick add keeps a line that was not created")
struct QuickAddRowRestoreTests {
  @MainActor
  @Test("the store reports a failed create, then a successful retry")
  func inlineCreateReportsWhetherTheTaskWasCreated() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    core.createTaskError = .validation(field: "title", message: "Injected capture failure.")

    let failed = await store.createInlineTask("Pay the invoice", destination: .inbox)

    #expect(!failed)
    let open = try await core.preview.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
    #expect(!open.tasks.contains { $0.title == "Pay the invoice" })
    #expect(store.errorMessage != nil)

    core.createTaskError = nil
    let created = await store.createInlineTask("Pay the invoice", destination: .inbox)

    #expect(created)
    let after = try await core.preview.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0)
    #expect(after.tasks.contains { $0.title == "Pay the invoice" })
  }

  @MainActor
  @Test("a blank line is not a created task")
  func aBlankInlineLineIsNotCreated() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.refresh()

    let created = await store.createInlineTask("   ", destination: .inbox)

    #expect(!created)
    #expect(store.errorMessage == nil)
  }

  @MainActor
  @Test("the latest failed line returns directly to an empty field with its original title choice")
  func restoreLatestLine() throws {
    let draft = InlineCaptureDraft()
    draft.title = "Book tomorrow"
    draft.keepsOriginalTitle = true
    let line = try #require(draft.takeForSubmission())
    #expect(draft.title.isEmpty)
    #expect(!draft.keepsOriginalTitle)
    draft.recover(line)
    #expect(draft.title == "Book tomorrow")
    #expect(draft.keepsOriginalTitle)
    #expect(draft.unsent.isEmpty)
  }

  @MainActor
  @Test("rapid failed lines can be edited in either order without overwriting the current line")
  func recoverOverlappingLines() throws {
    let draft = InlineCaptureDraft()
    draft.title = "First"
    let first = try #require(draft.takeForSubmission())
    draft.title = "Second tomorrow"
    draft.keepsOriginalTitle = true
    let second = try #require(draft.takeForSubmission())
    draft.recover(first)
    #expect(draft.title.isEmpty)
    draft.title = "Third"
    draft.recover(second)
    #expect(draft.unsent.map(\.text) == ["First", "Second tomorrow"])
    draft.resume(second)
    #expect(draft.title == "Second tomorrow")
    #expect(draft.keepsOriginalTitle)
    #expect(draft.unsent.map(\.text) == ["First", "Third"])
    _ = draft.takeForSubmission()
    draft.resume(first)
    #expect(draft.title == "First")
    #expect(!draft.keepsOriginalTitle)
    #expect(draft.unsent.map(\.text) == ["Third"])
  }

  @MainActor
  @Test("the mounted quick-add field shows the active destination's draft when switching back and forth")
  func fieldFollowsDestination() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    func row(_ destination: InlineCaptureDestination) -> QuickAddRow {
      QuickAddRow(
        draft: store.inlineDraft(for: destination), placeholder: "Add a task",
        openTask: store.inspectRelatedTask, store: store
      ) { _ in false }
    }
    func editableField(in view: NSView) -> NSTextField? {
      if let field = view as? NSTextField, field.isEditable { return field }
      for child in view.subviews {
        if let field = editableField(in: child) { return field }
      }
      return nil
    }

    store.inlineDraft(for: .inbox).title = "Inbox draft"
    store.inlineDraft(for: .today).title = "Today draft"
    let host = NSHostingView(rootView: row(.inbox))
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 500, height: 120),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    for (destination, expected) in [
      (InlineCaptureDestination.inbox, "Inbox draft"),
      (.today, "Today draft"), (.inbox, "Inbox draft"),
    ] {
      host.rootView = row(destination)
      host.layoutSubtreeIfNeeded()
      let field = try #require(editableField(in: host))
      #expect(field.stringValue == expected)
    }
  }

  @MainActor
  @Test("resuming a task over spaces does not leave a blank item in the drafts menu")
  func resumeOverWhitespace() throws {
    let draft = InlineCaptureDraft()
    draft.title = "Pick up the package"
    let line = try #require(draft.takeForSubmission())
    draft.title = "  "
    draft.recover(line)
    #expect(draft.title == "  ")
    draft.resume(line)
    #expect(draft.title == line.text)
    #expect(draft.unsent.isEmpty)
  }

  @MainActor
  @Test("a failure stays in its list across navigation and retry creates exactly one literal task there")
  func retryInOriginalList() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let list = try #require(store.orderedLists.first)
    let destination = InlineCaptureDestination.list(list.id)
    let draft = store.inlineDraft(for: destination)
    draft.title = "Call tomorrow 30 min"
    draft.keepsOriginalTitle = true
    let title = draft.title
    let write = ReviewGate()
    core.createTaskGate = { await write.hold() }
    core.createTaskError = .validation(field: "title", message: "Temporary failure")
    let create: @MainActor (InlineCaptureDraft.Line) async -> Bool = { line in
      await store.createInlineTask(
        line.text, destination: destination, keepOriginalTitle: line.keepOriginal, corrections: line.corrections)
    }
    let first = try #require(draft.submit(using: create))
    await write.waitUntilHeld()
    draft.title = "Write the next line"
    let elsewhere = store.inlineDraft(for: .today)
    elsewhere.title = "Today's draft"
    await write.release()
    await first.value
    let returned = store.inlineDraft(for: destination)
    #expect(returned === draft)
    #expect(returned.receipt == nil)
    returned.resume(try #require(returned.unsent.first))
    core.createTaskGate = nil
    core.createTaskError = nil
    returned.receiptLifetime = nil
    let retry = try #require(returned.submit(using: create))
    await retry.value
    let tasks = try await core.preview.listTasks(
      status: "open", listID: list.id, priority: nil,
      text: nil, limit: 100, offset: 0)
    #expect(tasks.tasks.filter { $0.title == title }.count == 1)
    #expect(returned.receipt?.task.title == title)
    #expect(returned.unsent.map(\.text) == ["Write the next line"])
    #expect(elsewhere.title == "Today's draft")
  }
}
