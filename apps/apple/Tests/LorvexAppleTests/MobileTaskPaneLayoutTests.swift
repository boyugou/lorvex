#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing

  @testable import LorvexMobile

  @Suite("Task preview across column widths")
  @MainActor
  struct MobileTaskPaneLayoutTests {
    @MainActor @Observable fileprivate final class Page {
      var selection: String?
      var listWidth: CGFloat = 0
      var pane: String?
      var screen: String?
    }

    private struct Detail: View {
      @Environment(\.mobileDetailPresentation) private var presentation
      let id: String
      let page: Page

      var body: some View {
        Text(id).onAppear {
          if presentation == .pane { page.pane = id } else { page.screen = id }
        }
      }
    }

    @Test("Narrowing drops an automatic preview and keeps a deliberate choice")
    func switchWidths() async throws {
      let page = Page()
      let host = NSHostingView(
        rootView: NavigationStack {
          MobileAdaptiveListDetail(
            selection: Binding(get: { page.selection }, set: { page.selection = $0 }),
            first: "First"
          ) {
            Color.clear.onGeometryChange(for: CGFloat.self) {
              $0.size.width
            } action: {
              page.listWidth = $0
            }
          } detail: { id in
            Detail(id: id, page: page)
          } placeholder: {
            Color.clear
          }
        })
      let window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 560, height: 680),
        styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = host
      defer { window.contentView = nil }

      @MainActor func resize(_ width: CGFloat, until ready: () -> Bool) async throws {
        window.setContentSize(NSSize(width: width, height: 680))
        // Allow SwiftUI to deliver geometry and navigation on separate
        // turns even when other tests are sharing the main actor.
        for _ in 0..<100 {
          host.layoutSubtreeIfNeeded()
          try await Task.sleep(for: .milliseconds(20))
          if ready() { return }
        }
        Issue.record(
          "Window \(width), list \(page.listWidth), selection \(String(describing: page.selection)), pane \(String(describing: page.pane)), screen \(String(describing: page.screen))"
        )
      }

      try await resize(560) { page.listWidth > 500 }
      #expect(page.selection == nil)
      try await resize(1000) { page.pane == "First" && page.listWidth < 500 }
      try await resize(560) { page.selection == nil && page.listWidth > 500 }
      #expect(page.screen == nil)
      try await resize(1000) { page.selection == "First" && page.listWidth < 500 }
      page.selection = "Chosen"
      try await resize(1000) { page.pane == "Chosen" }
      try await resize(560) { page.screen == "Chosen" }
      #expect(page.selection == "Chosen")
    }
  }
#endif
