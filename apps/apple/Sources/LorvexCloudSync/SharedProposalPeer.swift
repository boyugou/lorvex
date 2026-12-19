#if DEBUG && os(macOS)
  import Darwin
  import Foundation
  import LorvexCore

  extension SharedProposalProbe {
    /// Publish only after the receiver has loaded its empty baseline.
    /// Leave the zone alive until it has read back its decision.
    static func exercisePeer(_ run: UUID, in zone: CloudKitProposalZone) async throws {
      let source = try SwiftLorvexCoreService.inMemory()
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      _ = try source.enableProposalSource(scope: zone.scope)
      print("Pairing UUID: \(run.uuidString)")
      try await waitForCommand("publish")
      let weekly = CommandLine.arguments.contains("--weekly-offer")
      if weekly {
        let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
        _ = try await source.proposeTaskForMcp(
          draft: .init(
            title: "Prepare studio notes", dueDate: day, plannedDate: day, plannedTime: 840..<865,
            recurrence: .init(freq: .weekly, byDay: ["WE"])),
          checklist: ["Choose photographs", "Check dates"], reminders: ["2038-01-06T13:45:00Z"],
          reason: "Weekly studio meeting", reference: "paired-studio")
      } else {
        _ = try await source.proposeTaskForMcp(
          draft: .init(title: "Collect the print samples"),
          reason: "The studio confirmed the proofs are ready.", reference: "paired-prints")
      }
      guard let publication = try publisher.publications().first,
        case .pending = try await publisher.refresh(publication).record.state
      else { throw ProposalCommitError.incomplete }
      print("Published the sample. Wait for the receiver to finish.")
      try await waitForCommand("finish")
      guard let item = try publisher.publications().first else { throw ProposalCommitError.incomplete }
      switch try await publisher.refresh(item).record.state {
      case .added(let id, _):
        let task = try await source.loadTask(id: id)
        if weekly {
          try EditedProposalSample.verify(task)
        } else if task.title != "Collect the print samples" {
          throw ProposalCommitError.incomplete
        }
        guard try await source.loadSearchIndexTasks().count == 1,
          try source.pendingOutbound().isEmpty
        else { throw ProposalCommitError.incomplete }
        print("Source imported exactly one accepted task.")
      case .dismissed:
        guard !weekly, try await source.loadSearchIndexTasks().isEmpty else { throw ProposalCommitError.incomplete }
        print("Source confirmed decline without creating a task.")
      default: throw ProposalCommitError.incomplete
      }
      guard try publisher.publications().isEmpty, try await zone.inbox().pending.isEmpty
      else { throw ProposalCommitError.incomplete }
    }

    private static func waitForCommand(_ word: String) async throws {
      print("Enter \(word) within five minutes.")
      let accepted = await Task.detached {
        var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        return poll(&descriptor, 1, 300_000) == 1 && readLine() == word
      }.value
      guard accepted else { throw ProposalCommitError.incomplete }
    }
  }
#endif
