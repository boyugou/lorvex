#if DEBUG && os(iOS)
  import UIKit

  /// Dev/QA only: with `-lorvexSlowAnimations <factor>`, every animation in the
  /// app's windows runs `<factor>` times slower, so a screen recording can show
  /// what a sheet or dialog draws while it slides in or away. It slows the
  /// windows' layer time, as the simulator's Slow Animations menu does, without
  /// opening Simulator.app.
  @MainActor
  enum DebugSlowAnimations {
    static func applyIfRequested() {
      let args = CommandLine.arguments
      guard let index = args.firstIndex(of: "-lorvexSlowAnimations"), index + 1 < args.count,
        let factor = Float(args[index + 1]), factor > 0
      else { return }
      for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows { window.layer.speed = 1 / factor }
      }
    }
  }
#endif
