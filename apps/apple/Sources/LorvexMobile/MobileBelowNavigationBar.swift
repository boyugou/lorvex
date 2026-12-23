import SwiftUI

#if os(iOS)
  import UIKit
#endif

extension View {
  /// Before iOS 27 a screen pushed as a sheet goes away can come up with no
  /// top safe area, so its first rows sit under the bar and the clock. This
  /// adds the inset UIKit left out.
  @ViewBuilder func belowNavigationBar() -> some View {
    #if os(iOS)
      if #available(iOS 27, *) {
        self
      } else {
        modifier(BelowNavigationBar())
      }
    #else
      self
    #endif
  }
}

#if os(iOS)
  private struct BelowNavigationBar: ViewModifier {
    @State private var missing: CGFloat = 0

    func body(content: Content) -> some View {
      // Not `additionalSafeAreaInsets`: on iOS 18 such a screen's insets stay
      // at zero whatever its controller adds.
      content
        .safeAreaPadding(.top, missing)
        .background(NavigationBarProbe { missing = $0 })
    }
  }

  /// Reports how far the navigation bar covers a screen that has no top safe
  /// area of its own.
  private struct NavigationBarProbe: UIViewRepresentable {
    let report: (CGFloat) -> Void

    final class ProbeView: UIView {
      var report: (CGFloat) -> Void = { _ in }
      private var reported: CGFloat = 0

      override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        // Every pushed screen starts without an inset. UIKit sets it when it
        // lays the screen out for the transition, later in this turn.
        DispatchQueue.main.async { [weak self] in
          self?.settle()
          self?.screen?.transitionCoordinator?.animate(alongsideTransition: nil) { _ in self?.settle() }
        }
      }

      override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        guard reported > 0 else { return }
        DispatchQueue.main.async { [weak self] in self?.settle() }
      }

      /// The controller the navigation controller pushed.
      private var screen: UIViewController? {
        var ancestor = next
        while let current = ancestor {
          if let controller = current as? UIViewController, controller.parent is UINavigationController {
            return controller
          }
          ancestor = current.next
        }
        return nil
      }

      private func settle() {
        guard window != nil, let screen, let navigation = screen.navigationController,
          !navigation.isNavigationBarHidden
        else { return }
        let bar = navigation.navigationBar
        let covered = max(0, screen.view.convert(bar.bounds, from: bar).maxY)
        let missing = screen.view.safeAreaInsets.top < 1 ? covered : 0
        guard missing != reported else { return }
        reported = missing
        report(missing)
      }
    }

    func makeUIView(context: Context) -> ProbeView {
      let view = ProbeView()
      view.isUserInteractionEnabled = false
      view.report = report
      return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {}
  }
#endif
