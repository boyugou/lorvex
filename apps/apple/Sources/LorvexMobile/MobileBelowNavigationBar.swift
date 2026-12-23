import SwiftUI

#if os(iOS)
  import UIKit
#endif

extension View {
  /// Before iOS 27 a screen pushed as a sheet goes away can come up with no
  /// top safe area, so its first rows sit under the bar and the clock. This
  /// gives such a screen the inset UIKit left out.
  @ViewBuilder func belowNavigationBar() -> some View {
    #if os(iOS)
      if #available(iOS 27, *) {
        self
      } else {
        background(NavigationBarInset())
      }
    #else
      self
    #endif
  }
}

#if os(iOS)
  private struct NavigationBarInset: UIViewRepresentable {
    final class InsetView: UIView {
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
        guard screen?.additionalSafeAreaInsets.top ?? 0 > 0 else { return }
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
        let given = screen.view.safeAreaInsets.top - screen.additionalSafeAreaInsets.top
        let missing = given < 1 ? covered : 0
        if screen.additionalSafeAreaInsets.top != missing { screen.additionalSafeAreaInsets.top = missing }
      }
    }

    func makeUIView(context: Context) -> InsetView {
      let view = InsetView()
      view.isUserInteractionEnabled = false
      return view
    }

    func updateUIView(_ view: InsetView, context: Context) {}
  }
#endif
