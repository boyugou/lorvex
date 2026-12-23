#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  /// The chips of a capture line, which the palette, Quick Capture, the quick-add
  /// fields, and the menu bar share.
  @MainActor
  struct CaptureChipTests {
    private var words: [LorvexCapturePreview.Word] {
      LorvexCapturePreview(
        parse: LorvexCaptureParser.parse(
          "Call the caterer tomorrow 3pm 20 min #Offsite by friday #menu #vendor-review urgent",
          lists: [.init(id: "l1", name: "Offsite")], todayWeekday: 3, today: "2026-09-22",
          languages: ["en-US"]),
        logicalDay: "2026-09-22"
      ).words
    }

    private func size(_ view: some View) -> CGSize { NSHostingView(rootView: view.fixedSize()).fittingSize }

    @Test("Every chip is as tall as the next, with or without a symbol and an editor")
    func chipsAreEven() {
      #expect(words.count >= 6)
      for word in words {
        #expect(size(CaptureChip(word)).height == CaptureChip.height)
        #expect(size(CaptureChip(word, opensEditor: true)).height == CaptureChip.height)
      }
    }

    @Test("The calendar marks the planned day and the flag the deadline, as in a task row")
    func symbols() {
      #expect(words.first { $0.id == "when" }?.systemImage == "calendar")
      #expect(words.first { $0.id == "due" }?.systemImage == "flag")
      // Every kind of word has a symbol; a tag's label brings its own mark.
      let bare = words.filter { $0.systemImage == nil }
      #expect(!bare.isEmpty)
      #expect(bare.allSatisfy { $0.label.hasPrefix("#") })
    }

    @Test("Chips wrap in even rows inside a narrow field, and one too long for the field is cut")
    func chipsWrap() {
      let preview = LorvexCapturePreview(
        parse: LorvexCaptureParser.parse(
          "Call the caterer tomorrow 3pm by friday #menu #a-tag-that-is-much-longer-than-the-whole-field-is",
          lists: [], todayWeekday: 3, today: "2026-09-22", languages: ["en-US"]),
        logicalDay: "2026-09-22")
      let line = NSHostingView(rootView: QuickAddPreviewLine(preview: preview).frame(width: 180))
      let height = line.fittingSize.height
      #expect(line.fittingSize.width == 180)
      let rows = (height + LorvexDesign.Spacing.xs) / (CaptureChip.height + LorvexDesign.Spacing.xs)
      #expect(rows == rows.rounded())
      #expect(rows >= 3)
    }
  }
#endif
