#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  @MainActor
  struct CommandPaletteModelTests {
    private func palette(_ core: (any LorvexCoreServicing)? = nil) async throws -> (AppStore, CommandPaletteModel) {
      let store: AppStore
      if let core { store = AppStore(core: core) } else { store = AppStore(core: try await makeSeededInMemoryCore()) }
      await store.refresh()
      return (store, CommandPaletteModel(store: store))
    }

    /// Waits for the search itself. The tests of a process share its main thread, so a limit in
    /// seconds would measure the other tests.
    private func settle(_ model: CommandPaletteModel, on line: String) async throws {
      while let search = model.searching { await search.value }
      #expect(model.query == line)
      #expect(model.isSettled)
      #expect(model.shown.line == line)
    }

    @Test("Return pressed before the search answers opens the match it finds, not a new task")
    func returnWaitsForTheSearch() async throws {
      let (store, model) = try await palette()
      var closed = 0
      model.close = { closed += 1 }
      model.query = "offsite venue"
      model.runHighlighted()
      #expect(closed == 0)
      try await settle(model, on: "offsite venue")
      #expect(closed == 1)
      #expect(store.selectedTaskID == LorvexPreviewSeedID.venueTask)
    }

    @Test("Return on Assistant Activity opens its window and closes the palette")
    func returnOpensAWindow() async throws {
      let (_, model) = try await palette()
      var opened: [LorvexWindowID] = []
      var closed = 0
      model.openWindow = { opened.append($0) }
      model.close = { closed += 1 }
      model.query = "assistant activity"
      model.runHighlighted()
      try await settle(model, on: "assistant activity")
      #expect(opened == [.assistantActivity])
      #expect(closed == 1)
    }

    @Test("A key typed after an early Return takes the Return back")
    func typingOnCancelsAnEarlyReturn() async throws {
      let (_, model) = try await palette()
      var closed = 0
      model.close = { closed += 1 }
      model.query = "offsite"
      model.runHighlighted()
      model.query = "offsite v"
      try await settle(model, on: "offsite v")
      #expect(closed == 0)
    }

    @Test("A Return whose search fails runs nothing, and the palette says the search failed")
    func aFailedSearchRunsNothing() async throws {
      let core = StubCoreService(preview: try await makeSeededInMemoryCore())
      core.searchTasksGate = { _ in throw LorvexCoreError.unsupportedOperation("Injected search failure.") }
      let (_, model) = try await palette(core)
      var closed = 0
      model.close = { closed += 1 }
      model.query = "offsite"
      model.runHighlighted()
      try await settle(model, on: "offsite")
      #expect(closed == 0)
      #expect(model.searchError != nil)
      #expect(model.shown.rows.last?.id == "create")
    }

    @Test("Escape takes back a Return that still waits for its search")
    func closingCancelsAnEarlyReturn() async throws {
      let (store, model) = try await palette()
      var closed = 0
      model.close = { closed += 1 }
      model.query = "offsite venue"
      let pending = try #require(model.searching)
      model.runHighlighted()
      model.cancel()
      await pending.value
      #expect(closed == 1)
      #expect(store.selectedTaskID == nil)
    }

    @Test("While a search is late, only the earlier rows that still match stay up")
    func aLateSearchKeepsTheRowsThatMatch() async throws {
      let core = StubCoreService(preview: try await makeSeededInMemoryCore())
      let gate = ReviewGate()
      core.searchTasksGate = { query in
        if query == "offsite ven" { await gate.hold() }
      }
      let (_, model) = try await palette(core)
      model.query = "offsite"
      try await settle(model, on: "offsite")
      let matches = model.shown.groups.first { $0.title == "Tasks" }?.results.count ?? 0
      #expect(matches > 1)
      model.query = "offsite ven"
      #expect(model.shown.line == "offsite")
      #expect(try await waitForUIState { model.showsProgress })
      #expect(model.shown.line == "offsite ven")
      #expect(!model.isSettled)
      #expect(model.showsProgress)
      #expect(model.shown.groups.first?.results.map(\.localizedTitle) == ["Book the offsite venue"])
      await gate.release()
      try await settle(model, on: "offsite ven")
      #expect(!model.showsProgress)
      #expect(model.shown.groups.first?.results.map(\.localizedTitle) == ["Book the offsite venue"])
    }

    @Test("A late search for a line typed over never brings its rows back")
    func aSearchTypedOverStaysAway() async throws {
      let core = StubCoreService(preview: try await makeSeededInMemoryCore())
      let gate = ReviewGate()
      core.searchTasksGate = { _ in await gate.hold() }
      let (_, model) = try await palette(core)
      model.query = "offsite"
      let pending = try #require(model.searching)
      await gate.waitUntilHeld()
      model.query = ""
      await gate.release()
      await pending.value
      #expect(model.shown.line.isEmpty)
      #expect(!model.showsProgress)
    }

    @Test("Choosing capture while Return waits cannot also open the search match")
    func onePaletteChoiceWhileSearching() async throws {
      let core = try await makeSeededInMemoryCore()
      let (store, model) = try await palette(core)
      var closed = 0
      model.close = { closed += 1 }
      model.query = "offsite venue"
      let pending = try #require(model.searching)
      model.runHighlighted()
      model.createTask()
      await pending.value
      #expect(closed == 1)
      #expect(store.selectedTaskID == nil)
      try await expectCapture(core, title: "offsite venue")
    }

    @Test("Keep title as typed uses the final words even before rows catch up")
    func literalCaptureDuringTyping() async throws {
      let core = try await makeSeededInMemoryCore()
      let (_, model) = try await palette(core)
      model.query = "Prepare labels tomorrow"
      try await settle(model, on: model.query)
      let literal = try #require(model.shown.rows.first { $0.id == "createOriginalTitle" })
      model.query = "Prepare labels tomorrow for printing"
      model.run(literal)
      try await expectCapture(core, title: model.query)
    }

    private func expectCapture(_ core: any LorvexCoreServicing, title: String) async throws {
      let saved = try await waitForUIState {
        let found = try await core.searchTasks(query: title, status: "all", limit: 20, offset: 0).tasks
        return found.contains { $0.title == title }
      }
      #expect(saved)
    }

    @Test("Closing the sheet with Command-K retires Return while a search is still running")
    func externalDismissalCancelsReturn() async throws {
      let core = StubCoreService(preview: try await makeSeededInMemoryCore())
      let gate = ReviewGate()
      core.searchTasksGate = { _ in await gate.hold() }
      let (store, model) = try await palette(core)
      var closed = 0
      model.close = { closed += 1 }
      store.showCommandPalette = true
      model.query = "offsite venue"
      let pending = try #require(model.searching)
      model.runHighlighted()
      await gate.waitUntilHeld()
      store.showCommandPalette = false
      await gate.release()
      await pending.value
      #expect(closed == 0)
      #expect(store.selectedTaskID == nil)
      #expect(!model.showsProgress)
    }

    @Test("A second Return during dismissal cannot send a second action")
    func repeatedReturnAfterChoice() async throws {
      let (_, model) = try await palette()
      var opened: [LorvexWindowID] = []
      model.openWindow = { opened.append($0) }
      model.query = "assistant activity"
      try await settle(model, on: model.query)
      model.runHighlighted()
      model.runHighlighted()
      #expect(opened == [.assistantActivity])
    }

    @Test("Command-Return writes the line down whichever row is highlighted")
    func commandReturnCreates() async throws {
      let core = try await makeSeededInMemoryCore()
      let (_, model) = try await palette(core)
      model.query = "offsite"
      try await settle(model, on: "offsite")
      #expect(model.shown.pinned?.isNewTask == true)
      model.createTask()
      try await expectCapture(core, title: "offsite")
    }

    @Test("A row that slides under a resting pointer leaves the highlight on the first match")
    func aRestingPointerDoesNotTakeTheHighlight() async throws {
      let (_, model) = try await palette()
      model.query = "offsite"
      try await settle(model, on: "offsite")
      let rest = CGPoint(x: 80, y: 200)
      model.pointer(at: rest, over: 2)
      #expect(model.highlightedIndex == 0)
      model.pointer(at: rest, over: 1)
      #expect(model.highlightedIndex == 0)
      model.pointer(at: CGPoint(x: 81, y: 200), over: 1)
      #expect(model.highlightedIndex == 1)
    }

    @Test("The highlight wraps, so one step up from the first match is New Task")
    func theHighlightWraps() async throws {
      let (_, model) = try await palette()
      model.query = "offsite"
      try await settle(model, on: "offsite")
      model.moveHighlight(-1)
      #expect(model.highlightedID == "create")
      model.moveHighlight(1)
      #expect(model.highlightedIndex == 0)
    }

    @Test("Choosing a habit or an event opens it where it lives")
    func habitsAndEventsOpenWhereTheyLive() async throws {
      let (store, model) = try await palette()
      model.run(.openHabit(id: "habit-1", name: "Walk", icon: nil, colorHex: nil, cue: nil))
      #expect(store.selection == .habits)
      #expect(store.selectedHabitID == "habit-1")
      let event = CalendarTimelineEvent(
        id: "e1", title: "Dentist", source: "test", editable: true, startDate: "2026-06-12", startTime: "09:00",
        endDate: "2026-06-12", endTime: "09:30", allDay: false, location: nil, color: nil, eventType: "event",
        timezone: nil, isRecurring: false)
      CommandPaletteModel(store: store).run(.openEvent(event: event, subtitle: ""))
      #expect(store.selection == .calendar)
      #expect(store.calendarPendingDayKey == "2026-06-12")
    }

    @Test("The panel fits its rows and scrolls past a limit, and the field never moves")
    func thePanelGrowsDownwards() async throws {
      let (_, model) = try await palette()
      let host = NSHostingView(rootView: CommandPaletteView(model: model))
      let panel = PaletteTestPanel(
        contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      panel.contentView = host
      defer { panel.contentView = nil }
      host.layoutSubtreeIfNeeded()
      let size = host.fittingSize
      let field = try #require(paletteField(host))
      let place = field.convert(field.bounds, to: host)
      var heights: [String: CGFloat] = [:]
      for line in ["offsite", "zzzz", "e"] {
        model.query = line
        // The panel shows its New Task row alone while an answer is late, so a
        // new height does not say that the search has answered.
        try await settle(model, on: line)
        // The field and the rows are drawn from the same model, so the rows are
        // up once the field shows the line.
        #expect(
          try await waitForUIState {
            host.layoutSubtreeIfNeeded()
            return field.stringValue == line
          })
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == size)
        #expect(field.convert(field.bounds, to: host) == place)
        let list = try #require(scrollView(host))
        heights[line] = list.frame.height
        #expect(list.frame.height <= CommandPaletteMetrics.listLimit)
        if line != "e" {
          #expect(abs((list.documentView?.frame.height ?? 0) - list.frame.height) < 1)
        }
      }
      #expect(try #require(heights["zzzz"]) < #require(heights["offsite"]))
      #expect(heights["e"] == CommandPaletteMetrics.listLimit)
    }

    @Test("A click beside the panel closes the palette, and one on it or in another window does not")
    func clicksOutsideThePanel() async throws {
      let (store, _) = try await palette()
      let host = NSHostingView(rootView: CommandPaletteView(store: store, initialQuery: "zzzz"))
      let panel = PaletteTestPanel(
        contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      panel.contentView = host
      defer { panel.contentView = nil }
      try await layOut(host) {
        first(CommandPaletteSheetWindow.Probe.self, in: host).map {
          $0.bounds.height > 0 && $0.bounds.height < CommandPaletteMetrics.sheetHeight / 2
        } ?? false
      }
      let probe = try #require(first(CommandPaletteSheetWindow.Probe.self, in: host))
      let field = try #require(paletteField(host))
      #expect(probe.bounds.width == CommandPaletteMetrics.width)
      #expect(probe.bounds.height < CommandPaletteMetrics.sheetHeight / 2)
      let inField = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
      #expect(!probe.isOutsidePanel(inField, in: panel))
      // The clear part of the sheet, under a panel that holds one row.
      #expect(probe.isOutsidePanel(NSPoint(x: panel.frame.width / 2, y: 40), in: panel))
      #expect(probe.isOutsidePanel(NSPoint(x: 4, y: inField.y), in: panel))
      #expect(!probe.isOutsidePanel(.zero, in: NSWindow()))
      #expect(!probe.isOutsidePanel(.zero, in: nil))
    }

    /// Lays `host` out until `condition` holds. The search answers whenever it
    /// does, seconds later on a busy Mac; what the panel should then show is
    /// for the caller to check.
    private func layOut(_ host: NSView, until condition: () -> Bool) async throws {
      let deadline = ContinuousClock.now + .seconds(30)
      repeat {
        try await Task.sleep(for: .milliseconds(20))
        host.layoutSubtreeIfNeeded()
      } while !condition() && ContinuousClock.now < deadline
    }

    private func scrollView(_ view: NSView) -> NSScrollView? { first(NSScrollView.self, in: view) }

    private func first<V: NSView>(_ type: V.Type, in view: NSView) -> V? {
      if let match = view as? V { return match }
      for child in view.subviews {
        if let found = first(type, in: child) { return found }
      }
      return nil
    }
  }
#endif
