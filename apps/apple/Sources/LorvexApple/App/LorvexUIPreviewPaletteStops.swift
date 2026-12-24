#if DEBUG
  import AppKit
  import LorvexCore
  import SwiftUI

  extension LorvexUIPreview {
    /// The command palette on typed queries: the start of a list's name, where
    /// the jump leads, a word that begins no destination or list, a word only
    /// the notes hold, where the task rows quote them, a word that tasks, a
    /// habit, and events share, and a capture line with details, where the
    /// capture row names the task and its details.
    ///
    /// `-uiPreviewPaletteOnly` adds nothing typed, a sentence that matches only
    /// inside notes, a query nothing answers, and one that finds long titles.
    @MainActor
    static func emitPaletteStops(store: AppStore, beside window: NSWindow) async {
      let jumpQuery = tourList(in: store).map { String($0.displayName.prefix(4)) } ?? "Hab"
      var stops = [
        ("palette-jump", jumpQuery), ("palette-search", "offsite"), ("palette-notes", "team"),
        ("palette-habits", "review"), ("palette-capture", tourCaptureLine(in: store)),
      ]
      if CommandLine.arguments.contains("-uiPreviewPaletteOnly") {
        stops += [
          ("palette-launcher", ""), ("palette-sentence", "look into the home office"),
          ("palette-none", "Repot the fig tree"), ("palette-long", "the"),
        ]
      }
      for (stop, query) in stops {
        let palette = makeCommandPaletteWindow(store: store, query: query, beside: window)
        palette.showForTour()
        try? await Task.sleep(for: .seconds(2.5))
        emit("LORVEX_UI_PREVIEW_WINDOW=\(palette.windowNumber)")
        await emitStop(stop)
        palette.orderOut(nil)
      }
    }

    /// Every place a capture line is typed: Quick Capture on a line with each
    /// kind of detail, on more details than fit a line, on a title longer than
    /// the card, and with the keep-as-typed choice on, then the menu bar panel
    /// and Today's quick add in the main window.
    @MainActor
    static func emitCaptureStops(store: AppStore, beside window: NSWindow) async {
      let line = tourCaptureLine(in: store)
      let long =
        "Ask the venue whether the projector and the second screen are part of the room rate or rented apart"
      for (stop, text, keeps) in [
        ("quick-capture-plain", "Call the caterer", false), ("quick-capture-clock", "Call the caterer 3pm", false),
        ("quick-capture-filed", "Call the caterer", false),
        ("quick-capture", line, false), ("quick-capture-many", line + " by friday #menu #vendor-review urgent", false),
        ("quick-capture-long", long + " tomorrow 3pm #menu", false), ("quick-capture-kept", line, true),
      ] {
        let model = QuickCaptureModel(store: store)
        model.text = text
        model.keepsOriginalTitle = keeps
        if stop == "quick-capture-filed", let list = store.orderedLists.first(where: { !$0.isInbox }),
          let tomorrow = try? store.storageDate(daysFromLogicalToday: 1)
        {
          let original = store.captureParse(text)
          model.corrections.chooseDay(tomorrow, for: original, logicalDay: store.logicalTodayDateString)
          model.corrections.chooseList(id: list.id, name: list.displayName, for: original)
        }
        let capture = makeQuickCaptureWindow(model: model, store: store, beside: window)
        capture.showForTour()
        try? await Task.sleep(for: .seconds(1.5))
        emit("LORVEX_UI_PREVIEW_WINDOW=\(capture.windowNumber)")
        await emitStop(stop)
        capture.orderOut(nil)
      }
      let panel = await makeMenuBarPanelWindow(store: store, typed: line, beside: window)
      panel.showForTour()
      try? await Task.sleep(for: .seconds(2))
      emit("LORVEX_UI_PREVIEW_WINDOW=\(panel.windowNumber)")
      await emitStop("menubar-capture")
      panel.orderOut(nil)
      let draft = store.inlineDraft(for: .today)
      draft.title = "Call the caterer"
      try? await Task.sleep(for: .seconds(1))
      emit("LORVEX_UI_PREVIEW_WINDOW=\(window.windowNumber)")
      await emitStop("quick-add-plain")
      draft.title = line + " by friday #menu"
      try? await Task.sleep(for: .seconds(1))
      emit("LORVEX_UI_PREVIEW_WINDOW=\(window.windowNumber)")
      await emitStop("quick-add")
      draft.title = ""
    }

    /// The palette as the main window presents it: a real sheet, with text put
    /// into its field the way typing puts it there. Each stop logs the sheet's
    /// frame, so a sheet that moves while results change shows in the log.
    @MainActor
    static func emitPaletteSheetStops(store: AppStore, window: NSWindow) async {
      store.showCommandPalette = true
      try? await Task.sleep(for: .seconds(1.5))
      guard let sheet = window.attachedSheet else {
        emit("LORVEX_UI_PREVIEW_NOTE=no palette sheet")
        return
      }
      emit("LORVEX_UI_PREVIEW_NOTE=sheet level \(sheet.level.rawValue) window level \(window.level.rawValue)")
      let field = sheet.contentView.flatMap(firstTextField)
      for (index, text) in ["", "o", "offsite", "offsite zz", "re"].enumerated() {
        if let field, !text.isEmpty {
          sheet.makeFirstResponder(field)
          let editor = field.currentEditor() as? NSTextView
          editor?.insertText(text, replacementRange: NSRange(location: 0, length: field.stringValue.utf16.count))
        }
        try? await Task.sleep(for: .seconds(1))
        emit(
          "LORVEX_UI_PREVIEW_NOTE=sheet \"\(field?.stringValue ?? "?")\" frame \(sheet.frame) window \(window.frame)")
        emit("LORVEX_UI_PREVIEW_WINDOW=\(sheet.windowNumber)")
        await emitStop("palette-sheet-\(index)")
      }
      emit("LORVEX_UI_PREVIEW_WINDOW=\(window.windowNumber)")
      await emitStop("palette-sheet-parent")
      store.showCommandPalette = false
      try? await Task.sleep(for: .seconds(0.5))
    }

    @MainActor
    private static func firstTextField(in view: NSView) -> NSTextField? {
      if let field = view as? NSTextField, field.isEditable { return field }
      for child in view.subviews {
        if let found = firstTextField(in: child) { return found }
      }
      return nil
    }

    /// The command palette in a borderless window of its sheet's size, centered
    /// on the main window's screen, opened on `query` as if it had been typed.
    /// The sheet is clear around the panel, which a window capture cannot show
    /// over the main window, so the panel sits on a neutral backdrop.
    @MainActor
    private static func makeCommandPaletteWindow(
      store: AppStore, query: String, beside main: NSWindow
    ) -> NSWindow {
      let size = NSSize(
        width: CommandPaletteMetrics.width + 2 * FloatingWritingMetrics.shadowMargin,
        height: CommandPaletteMetrics.sheetHeight)
      let screen = main.screen?.visibleFrame ?? main.frame
      let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
      let palette = NSWindow(
        contentRect: NSRect(origin: origin, size: size),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false)
      palette.isReleasedWhenClosed = false
      palette.hasShadow = true
      palette.contentView = NSHostingView(
        rootView: CommandPaletteView(store: store, initialQuery: query)
          .background(Color(nsColor: .underPageBackgroundColor)).lorvexClockLocale()
          .lorvexProductTimeZone(from: store)
          .defaultAppStorage(previewDefaults))
      return palette
    }
  }
#endif
