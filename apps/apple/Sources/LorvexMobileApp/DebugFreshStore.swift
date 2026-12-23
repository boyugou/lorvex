#if DEBUG && targetEnvironment(simulator)
  import Foundation
  import LorvexCore

  /// Dev/QA only: `-lorvexFreshStore <token>` empties the simulator's store and settings
  /// before the first launch that carries that token. The interface tests pass one token
  /// for each test, so a test finds the sample day as it is seeded, whatever ran before
  /// it, and still finds its own changes when it launches the app again.
  enum DebugFreshStore {
    static func eraseIfRequested() {
      let files = FileManager.default
      let group = LorvexProductMetadata.appGroupIdentifier
      guard let token = UserDefaults.standard.string(forKey: "lorvexFreshStore"),
        let container = files.containerURL(forSecurityApplicationGroupIdentifier: group)
      else { return }
      let mark = container.appending(path: "fresh-store-token")
      guard (try? String(contentsOf: mark, encoding: .utf8)) != token else { return }
      try? files.removeItem(at: container.appending(path: "Lorvex"))
      for domain in [group, Bundle.main.bundleIdentifier].compactMap({ $0 }) {
        UserDefaults.standard.removePersistentDomain(forName: domain)
      }
      try? Data(token.utf8).write(to: mark)
    }
  }
#endif
