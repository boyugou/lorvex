import Foundation
import LorvexCore

extension AppStore {
  func loadRuntimeDiagnostics() async {
    await perform {
      runtimeDiagnostics = try await core.loadRuntimeDiagnostics()
    }
  }

  /// A failed read keeps the diagnostics on screen.
  func reloadRuntimeDiagnosticsIfShown() async {
    guard showsRuntimeDiagnostics, let loaded = try? await core.loadRuntimeDiagnostics() else { return }
    runtimeDiagnostics = loaded
  }
}
