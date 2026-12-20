#if DEBUG
  import AppKit
  import LorvexCore

  extension LorvexUIPreview {
    /// Exercise the real split-view policy on a Mac with a wider display.
    static func screenLimit(_ arguments: [String]) -> CGFloat? {
      guard let index = arguments.firstIndex(of: "-uiPreviewScreenWidth"),
        arguments.indices.contains(index + 1), let width = Double(arguments[index + 1]),
        width.isFinite, width > 0
      else { return nil }
      return CGFloat(width)
    }

    /// `-uiPreviewWindowSize <width>x<height>` sizes the tour's main window, in
    /// points, instead of the default 1440 x 900 (never larger than the roomiest
    /// display). The toolbar adds to the minimum content height.
    static var tourWindowSize: NSSize? {
      let arguments = CommandLine.arguments
      guard let index = arguments.firstIndex(of: "-uiPreviewWindowSize"),
        index + 1 < arguments.count
      else { return nil }
      let parts = arguments[index + 1].split(separator: "x").compactMap { Double($0) }
      guard parts.count == 2, parts.allSatisfy({ $0 > 0 }) else { return nil }
      return NSSize(width: parts[0], height: parts[1])
    }

    static func includesWorkspace(_ selection: SidebarSelection) -> Bool {
      if CommandLine.arguments.contains("-uiPreviewTasksOnly") { return selection == .tasks }
      if CommandLine.arguments.contains("-uiPreviewReviewsOnly") { return selection == .reviews }
      if CommandLine.arguments.contains("-uiPreviewHabitsOnly") { return selection == .habits }
      if CommandLine.arguments.contains("-uiPreviewMemoryOnly") { return selection == .memory }
      return !CommandLine.arguments.contains("-uiPreviewCalendarOnly") || selection == .calendar
    }

    @MainActor static weak var tourWindow: NSWindow?

    /// The toolbar and the hosted split view can change both the minimum
    /// and the frame on attachment. Apply the requested outer size once
    /// after that layout, never between stops. A later change is evidence.
    @MainActor static func settleTourWindow(_ window: NSWindow) async {
      tourWindow = window
      window.showForTour()
      try? await Task.sleep(for: .seconds(2))
      let target = tourWindowContentRect
      let frame = window.frameRect(forContentRect: target)
      window.setFrame(frame, display: true)
      try? await Task.sleep(for: .seconds(1))
    }

    @MainActor static func logTourSize(_ name: String) {
      guard let window = tourWindow else { return }
      print(
        "LORVEX_UI_PREVIEW_SIZE=\(name) frame=\(window.frame.size)"
          + " layout=\(window.contentLayoutRect.size) minimum=\(window.contentMinSize)")
    }
  }

  extension NSWindow {
    func showForTour() {
      if CommandLine.arguments.contains("-uiPreviewBehindDesktop") {
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
      }
      orderFrontRegardless()
    }
  }
#endif
