import Foundation
import GRDB

/// Interrupts a pool's reads when the host suspends its databases.
///
/// GRDB stops a suspended pool's writer alone. A read holds a lock on the shared
/// file as well, and iOS terminates an app that it suspends holding one.
final class ReaderSuspension {
  private let center: NotificationCenter
  private let observer: any NSObjectProtocol

  init(pool: DatabasePool, center: NotificationCenter = .default) {
    self.center = center
    observer = center.addObserver(
      forName: Database.suspendNotification, object: nil, queue: nil
    ) { [weak pool] _ in pool?.interrupt() }
  }

  deinit { center.removeObserver(observer) }
}
