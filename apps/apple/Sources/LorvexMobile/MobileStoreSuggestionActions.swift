import LorvexCore

enum MobileSuggestionOutcome: Equatable {
  case resolved, stale, compare(TaskSuggestionMatch), failed
}

extension MobileStore {
  /// Local ledger only. A shared offer must go through the cloud decision
  /// transaction, never a copy of this device's pending queue.
  func resolveLocalSuggestion(_ id: String, decision: TaskSuggestionDecision) async -> MobileSuggestionOutcome {
    guard snapshot.today.suggestions.contains(where: { $0.id == id }) else { return .stale }
    do {
      let task = try await core.resolveTaskSuggestion(id: id, decision: decision)
      snapshot.today.suggestions.removeAll { $0.id == id }
      if let task {
        replaceKnownTask(task)
        feedbackProvider.playFeedback(.captureSubmitted)
        await refreshAfterTaskCreation()
        return .resolved
      }
      await reconcileAfterCommittedMutation(source: "ios.suggestion.resolve") {
        await self.adoptToday(try await self.core.loadToday())
      }
      return decision == .dismiss ? .resolved : .stale
    } catch let match as TaskSuggestionMatch {
      return .compare(match)
    } catch {
      await presentUserFacingError(error)
      return .failed
    }
  }
}

#if DEBUG
  extension MobileStore {
    static func seedSuggestions(in service: SwiftLorvexCoreService) async {
      let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      _ = try? await service.proposeTaskForMcp(
        draft: .init(title: "Prepare the weekly studio brief", estimatedMinutes: 25,
          dueDate: day, recurrence: .init(freq: .weekly, byDay: ["WE"])),
        checklist: ["Choose three highlights", "Include a link to the prototype"],
        reason: "The studio meets every Thursday. A short brief on Wednesday gives everyone time to read it.",
        reference: "sample-brief")
      _ = try? await service.proposeTaskForMcp(
        draft: .init(title: "Collect the print samples"),
        reason: "The printer confirmed the new proofs are ready for pickup.", reference: "sample-proofs")
      if let task = try? await service.createTask(title: "Reserve the gallery", notes: "") {
        _ = try? await service.proposeDeadlineForMcp(taskID: task.id, expected: nil, proposed: "2038-01-08",
          reason: "Reservations close on Friday.", reference: "sample-gallery")
      }
    }
  }
#endif
