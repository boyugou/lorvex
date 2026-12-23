#if os(iOS)
  import SwiftUI
  import UIKit

  extension View {
    /// Opens capture on a tap of the round + in the tab bar, before iOS 27
    /// selects the tab the button is made of.
    ///
    /// iOS 27 has a role for such a button. Until then it is a tab with the
    /// search role, and a tap selects that tab for a moment even though the
    /// selection binding refuses it. SwiftUI then takes the search tab for the
    /// one on screen: a field in the tab that really is there still gets the
    /// keyboard, but no focus state hears of it, so a task's page offered no Done
    /// after any capture. Selecting the tab for real and going back repairs the
    /// focus and blanks the navigation bar's buttons while it lasts. Answering
    /// before the selection leaves nothing to repair.
    ///
    /// Without a tab controller to ask, the selection binding still opens capture.
    @ViewBuilder
    func mobileCaptureTabTap(_ open: @escaping @MainActor () -> Void) -> some View {
      if #available(iOS 27, *) {
        self
      } else {
        background { CaptureTabProbe(open: open).accessibilityHidden(true) }
      }
    }
  }

  /// An invisible view that finds the tab controller of the window it is in.
  private struct CaptureTabProbe: UIViewRepresentable {
    let open: @MainActor () -> Void

    final class ProbeView: UIView {
      let gate = MobileCaptureTabGate()

      override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return gate.stepAside() }
        // The tab view beside this one may join the window after it.
        Task { @MainActor [weak self] in self?.guardTabs() }
      }

      func guardTabs() {
        guard let tabs = window?.rootViewController.flatMap(Self.tabController(in:)) else { return }
        gate.stand(before: tabs)
      }

      private static func tabController(in controller: UIViewController) -> UITabBarController? {
        (controller as? UITabBarController)
          ?? controller.children.lazy.compactMap { tabController(in: $0) }.first
      }
    }

    func makeUIView(context: Context) -> ProbeView {
      let view = ProbeView()
      view.isUserInteractionEnabled = false
      view.gate.open = open
      return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
      view.gate.open = open
      view.guardTabs()
    }
  }

  /// The tab controller's delegate in front of SwiftUI's own: it answers for the
  /// capture tab and passes every other question on.
  final class MobileCaptureTabGate: NSObject, UITabBarControllerDelegate {
    var open: @MainActor () -> Void = {}
    /// Read on the main thread only, where UIKit asks its delegates.
    nonisolated(unsafe) private weak var next: (any UITabBarControllerDelegate)?
    private weak var tabs: UITabBarController?

    func stand(before tabs: UITabBarController) {
      guard tabs.delegate !== self else { return }
      self.tabs = tabs
      next = tabs.delegate
      // UIKit notes what a delegate answers as it is set, so `next` comes first.
      tabs.delegate = self
    }

    /// Gives the tab controller its own delegate back: it does not keep this one alive.
    func stepAside() {
      guard let tabs, tabs.delegate === self else { return }
      tabs.delegate = next
    }

    func tabBarController(_ tabs: UITabBarController, shouldSelect controller: UIViewController) -> Bool {
      guard controller === tabs.viewControllers?.last else {
        return next?.tabBarController?(tabs, shouldSelect: controller) ?? true
      }
      open()
      return false
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
      super.responds(to: selector) || next?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
      next?.responds(to: selector) == true ? next : super.forwardingTarget(for: selector)
    }
  }
#endif
