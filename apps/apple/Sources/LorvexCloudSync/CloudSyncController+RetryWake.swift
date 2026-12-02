@preconcurrency import CloudKit
import Foundation

extension CloudSyncController {
  /// Queue eligible local edits for the automatic engine. On launch or
  /// foregrounding the persisted deadline may already have elapsed.
  public func noteLocalChanges() async {
    guard let engine, acceptsSyncTraffic else { return }
    registerReadyOutbox(on: engine)
  }

  private func registerReadyOutbox(on source: any CloudSyncEngineDriving) {
    do {
      var next = try store.earliestOutboundRetry()
      let instant = now()
      if let due = next, due <= instant {
        try store.rearmDueOutboundRetries(at: instant)
        next = try store.earliestOutboundRetry()
      }
      setOutboundRetryWake(at: next, for: source)
    } catch {
      handleRetryStoreError(error, for: source)
    }
    // Even an unreadable retry deadline must not block healthy active edits.
    do {
      let names = try store.unsyncedOutboundRecordNames(.active)
      if (try? store.cloudSyncEngineCheckpoint(.zoneEstablished)) != "1" {
        ensureZoneSaveQueued(on: source)
      }
      if !names.isEmpty {
        source.add(pendingRecordZoneChanges: names.map { .saveRecord(recordID($0)) })
      }
    } catch {
      handleRetryStoreError(error, for: source)
    }
  }

  func cancelOutboundRetryWake() {
    outboundRetryWake?.cancel()
    outboundRetryWake = nil
    outboundRetryDeadline = nil
  }

  /// Follow the earliest SQLite deadline, including a retry parked before
  /// this launch. The engine schedules network traffic once rows are active.
  func refreshOutboundRetryWake(for source: any CloudSyncEngineDriving) {
    guard engine === source, acceptsSyncTraffic else { return }
    do {
      let next = try store.earliestOutboundRetry()
      // A concurrent page read may have rearmed due rows outside that
      // page's sending scope. Let the wake register them with this engine.
      if let scheduled = outboundRetryDeadline, scheduled <= now() { return }
      setOutboundRetryWake(at: next, for: source)
    } catch {
      handleRetryStoreError(error, for: source)
    }
  }

  private func handleRetryStoreError(_ error: any Error, for source: any CloudSyncEngineDriving) {
    Self.log.error("Reading the outbound retry queue failed: \(String(describing: error), privacy: .public)")
    if outboundRetryWake == nil { setOutboundRetryWake(at: now().addingTimeInterval(60), for: source) }
  }

  private func setOutboundRetryWake(at next: Date?, for source: any CloudSyncEngineDriving) {
    guard next != outboundRetryDeadline else { return }
    cancelOutboundRetryWake()
    guard let deadline = next else { return }
    outboundRetryDeadline = deadline
    let delay = max(0, deadline.timeIntervalSince(now()))
    outboundRetryWake = Task { [weak self, weak source] in
      do { try await Task.sleep(for: .seconds(delay)) } catch { return }
      guard let self, let source else { return }
      await self.withEngineDatabaseAccess(for: source) { controller in
        guard !Task.isCancelled, controller.acceptsSyncTraffic else { return }
        controller.outboundRetryDeadline = nil
        controller.outboundRetryWake = nil
        controller.registerReadyOutbox(on: source)
      }
    }
  }
}
