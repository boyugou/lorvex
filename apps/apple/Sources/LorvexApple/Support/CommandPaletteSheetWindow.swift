import AppKit
import SwiftUI

/// Prepares the sheet the palette is presented in. AppKit draws a sheet as an
/// opaque card with a shadow; the palette draws its own panel, smaller than the
/// sheet, so the window has to be clear. Placed behind the panel, it also closes
/// the palette on a click outside the panel, beside it in the clear part of the
/// sheet or on the window behind.
struct CommandPaletteSheetWindow: NSViewRepresentable {
  let close: @MainActor () -> Void

  func makeNSView(context: Context) -> Probe { Probe() }
  func updateNSView(_ view: Probe, context: Context) { view.close = close }

  final class Probe: NSView {
    var close: @MainActor () -> Void = {}
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
      NotificationCenter.default.removeObserver(self)
      guard window != nil else { return }
      // AppKit adds the card after the content is laid out, so it can only be
      // taken away once the sheet is about to begin.
      NotificationCenter.default.addObserver(
        self, selector: #selector(clearCard), name: NSWindow.willBeginSheetNotification, object: nil)
      monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
        guard let self, self.isOutsidePanel(event.locationInWindow, in: event.window) else { return event }
        self.close()
        return nil
      }
    }

    /// Whether a click at `point` of `target` is one that closes the palette.
    /// A click in any other window belongs to that window.
    func isOutsidePanel(_ point: NSPoint, in target: NSWindow?) -> Bool {
      guard let window, let target else { return false }
      if target === window { return !bounds.contains(convert(point, from: nil)) }
      return target === window.sheetParent
    }

    /// The card is a material behind the content view. If a later system draws
    /// it elsewhere, the panel sits on a larger card and still works.
    @objc private func clearCard() {
      guard let window, let content = window.contentView else { return }
      window.isOpaque = false
      window.backgroundColor = .clear
      window.hasShadow = false
      for case let card as NSVisualEffectView in content.superview?.subviews ?? [] { card.isHidden = true }
    }
  }
}
