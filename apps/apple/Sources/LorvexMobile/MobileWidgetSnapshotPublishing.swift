import Foundation
import LorvexCore
import LorvexWidgetKitSupport

public protocol MobileWidgetSnapshotPublishing: Sendable {
  var factoryResetTarget: WidgetSnapshotFactoryResetTarget? { get }

  /// Publishes one transactionally captured source, so the projection never
  /// mixes Today, habit, list, and stats revisions and the managed-storage
  /// generation orders the write.
  @MainActor
  func publish(source: WidgetSnapshotSource) async throws -> WidgetSnapshot
  /// Whether the source should hold the day after its own as well, which only
  /// a paired Watch uses. It costs a second read of the day on every write.
  @MainActor var wantsNextDay: Bool { get }
}

extension MobileWidgetSnapshotPublishing {
  public var wantsNextDay: Bool { false }
  public var factoryResetTarget: WidgetSnapshotFactoryResetTarget? { nil }
}

/// The no-op mobile publisher used when no App Group is configured: an engine
/// with a nil `snapshotURL` (no write), a no-op reload, and no watch mirror. It
/// still returns the projected snapshot so callers observe the same value they
/// would from a real publish.
public struct NoopMobileWidgetSnapshotPublisher: MobileWidgetSnapshotPublishing {
  public init() {}

  public func publish(source: WidgetSnapshotSource) async throws -> WidgetSnapshot {
    try await WidgetSnapshotPublisher(
      destination: WidgetSnapshotPublisher.Destination(snapshotURL: nil, reload: {})
    ).publish(source: source)
  }
}

public struct MobileWidgetReloadTrigger: Sendable {
  let reload: @Sendable () -> Void

  public init(reload: @escaping @Sendable () -> Void) {
    self.reload = reload
  }

  func callAsFunction() {
    reload()
  }

  public static let glanceSurfaces = MobileWidgetReloadTrigger(reload: {
    GlanceSurfaceReloader.live.reloadAll()
  })
}

/// iOS / iPadOS host adapter over the shared `WidgetSnapshotPublisher`
/// engine.
///
/// Fills the engine `Destination` from the App-Group container (URL + system
/// Focus filter store) and reloads via `MobileWidgetReloadTrigger`. On iPhone
/// the factory attaches a `mirror` that forwards the projected snapshot value
/// to a Watch-specific mirror. That mirror derives a bounded replica containing
/// only the day's tasks, habits, briefing, and aggregate fields the watch
/// reads; widget-only list catalogs stay local.
public struct MobileFileWidgetSnapshotPublisher: MobileWidgetSnapshotPublishing {
  private let snapshotURL: URL
  private let managedDatabasePath: String?
  private let projector: WidgetSnapshotProjector
  private let focusFilterStore: FocusFilterStore?
  private let reloadTrigger: MobileWidgetReloadTrigger
  private let mirror: (@Sendable (WidgetSnapshot) async -> Void)?
  private let mirrorIsReachable: @Sendable () -> Bool

  public init(
    snapshotURL: URL,
    managedDatabasePath: String? = nil,
    projector: WidgetSnapshotProjector = WidgetSnapshotProjector(),
    focusFilterStore: FocusFilterStore? = nil,
    reloadTrigger: MobileWidgetReloadTrigger = .glanceSurfaces,
    mirror: (@Sendable (WidgetSnapshot) async -> Void)? = nil,
    mirrorIsReachable: @escaping @Sendable () -> Bool = { true }
  ) {
    self.snapshotURL = snapshotURL
    self.managedDatabasePath = managedDatabasePath
    self.projector = projector
    self.focusFilterStore = focusFilterStore
    self.reloadTrigger = reloadTrigger
    self.mirror = mirror
    self.mirrorIsReachable = mirrorIsReachable
  }

  public var factoryResetTarget: WidgetSnapshotFactoryResetTarget? {
    managedDatabasePath.map {
      WidgetSnapshotFactoryResetTarget(snapshotURL: snapshotURL, managedDatabasePath: $0, reload: reloadTrigger.reload)
    }
  }

  public var wantsNextDay: Bool { mirror != nil && mirrorIsReachable() }

  /// Returns a copy that forwards each published snapshot value to `mirror` (the
  /// paired watch on iPhone). `nil` leaves the publisher un-mirrored.
  /// `isReachable` is false while there is no watch to send to.
  public func mirroring(
    to mirror: (@Sendable (WidgetSnapshot) async -> Void)?,
    isReachable: @escaping @Sendable () -> Bool = { true }
  ) -> MobileFileWidgetSnapshotPublisher {
    MobileFileWidgetSnapshotPublisher(
      snapshotURL: snapshotURL,
      managedDatabasePath: managedDatabasePath,
      projector: projector,
      focusFilterStore: focusFilterStore,
      reloadTrigger: reloadTrigger,
      mirror: mirror,
      mirrorIsReachable: isReachable
    )
  }

  public func publish(source: WidgetSnapshotSource) async throws -> WidgetSnapshot {
    try await makePublisher().publish(source: source)
  }

  private func makePublisher() -> WidgetSnapshotPublisher {
    WidgetSnapshotPublisher(
      destination: WidgetSnapshotPublisher.Destination(
        snapshotURL: snapshotURL,
        managedDatabasePath: managedDatabasePath,
        focusFilterStore: focusFilterStore,
        reload: reloadTrigger.reload,
        mirror: mirror
      ),
      projector: projector
    )
  }

  public static func configuredFromEnvironment(
    _ environment: [String: String] = ProcessInfo.processInfo.environment,
    mirror: (@Sendable (WidgetSnapshot) async -> Void)? = nil,
    mirrorIsReachable: @escaping @Sendable () -> Bool = { true }
  ) -> (any MobileWidgetSnapshotPublishing)? {
    if let rawPath = environment["LORVEX_WIDGET_SNAPSHOT_PATH"], !rawPath.isEmpty {
      return MobileFileWidgetSnapshotPublisher(snapshotURL: URL(fileURLWithPath: rawPath))
        .mirroring(to: mirror, isReachable: mirrorIsReachable)
    }

    guard let appGroupID = configuredAppGroupID(environment) else {
      return nil
    }
    guard
      let containerURL = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: appGroupID
      )
    else {
      return nil
    }
    let snapshotURL = WidgetSnapshotLoader().snapshotURL(inAppGroupContainer: containerURL)
    let managedDatabasePath = try? SwiftLorvexCoreService.managedDatabasePath()
    let store = managedDatabasePath.map(FocusFilterStore.init(managedDatabasePath:))
    return MobileFileWidgetSnapshotPublisher(
      snapshotURL: snapshotURL,
      managedDatabasePath: managedDatabasePath,
      focusFilterStore: store
    )
    .mirroring(to: mirror, isReachable: mirrorIsReachable)
  }

  public static func configuredAppGroupID(
    _ environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> String? {
    if let appGroupID = environment["LORVEX_WIDGET_APP_GROUP_ID"], !appGroupID.isEmpty {
      return appGroupID
    }
    return LorvexProductMetadata.appGroupIdentifier
  }
}
