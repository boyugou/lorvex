#if DEBUG
  import Foundation
  import LorvexCloudSync
  import LorvexCore

  extension MobileStore {
    /// UIKit gives a silent wake a limited database lease. A slow or
    /// ignored read is harmless: activation fetches the inbox again.
    public func handleSuggestionWake(
      _ hint: ProposalZoneWake,
      deadline: Duration = .seconds(MobileStore.backgroundPushDrainDeadline),
      inBackground: @escaping @MainActor () -> Bool
    ) async -> MobileCloudSyncLifecycleResult {
      guard deadline > .zero, !Task.isCancelled else { return .noData }
      restoreSuggestionReceiver()
      guard let session = sharedReview, let receiver = session.receiver, hint.matches(receiver) else { return .noData }
      let race = CloudSyncLifecycleRace()
      let work = Task { @MainActor in
        race.finish(await discoverSuggestions(session, inBackground: inBackground))
      }
      let timer = Task.detached {
        do { try await Task.sleep(for: deadline) } catch { return }
        work.cancel()
        race.finish(.noData)
      }
      let result = await withTaskCancellationHandler {
        await race.value()
      } onCancel: {
        work.cancel()
        race.finish(.noData)
      }
      timer.cancel()
      return result
    }

    private func discoverSuggestions(
      _ session: SharedSuggestionReview, inBackground: @escaping @MainActor () -> Bool
    ) async -> MobileCloudSyncLifecycleResult {
      // Keep one trailing fetch. A wake during a read can describe a change
      // that arrived after the server took its snapshot.
      if sharedReviewBusy {
        guard waitingSuggestionWake != session.alertScope else { return .noData }
        waitingSuggestionWake = session.alertScope
        defer { if waitingSuggestionWake == session.alertScope { waitingSuggestionWake = nil } }
        guard await waitForReview(session) else { return .noData }
      }
      guard sharedReview === session, !Task.isCancelled, !isDataImportRunning, !DatabaseSuspension.isSuspended
      else { return .noData }
      let before = sharedReviewItems
      let result = await updateReview(session, wake: inBackground) { try await session.discover() }
      guard sharedReview === session, !Task.isCancelled else { return .noData }
      guard case .updated = result else { return .failed }
      return before == sharedReviewItems ? .noData : .newData
    }
  }
#endif
