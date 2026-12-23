import Foundation
import LorvexCore
import LorvexWidgetKitSupport

extension LorvexWatchStore {
  /// Completes one of Today's tasks.
  ///
  /// When the backend is the read-only snapshot and a mutation forwarder is
  /// configured, the mutation is forwarded to the paired iPhone instead of
  /// applied locally; every task action below does the same.
  public func completeTask(id: LorvexTask.ID) async {
    await performMutation(.completeTask(id: id)) { core in
      _ = try await core.completeTask(id: id)
    }
  }

  func undoCompletion(id: String) async {
    guard !isLoading, let delivery = mutationForwarder as? any LorvexWatchDeliveryManaging else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      if try await delivery.undoCompletion(id: id) {
        let status = deliveryStatus
        updateDeliveryStatus(
          LorvexWatchDeliveryStatus(
            pendingCommands: status.pendingCommands.filter { $0.id != id },
            appliedCommands: status.appliedCommands,
            rejectedCommands: status.rejectedCommands, journalUnavailable: status.journalUnavailable))
        await refresh()
      }
    } catch {
      failAction(error)
    }
  }

  /// Marks a task started (`in_progress`), which moves it up with the other
  /// started tasks at the top of Today.
  public func startTask(id: LorvexTask.ID) async {
    await performMutation(.startTask(id: id)) { core in
      _ = try await core.startTask(id: id)
    }
  }

  /// Takes a task out of the started state, back to open.
  public func pauseTask(id: LorvexTask.ID) async {
    await performMutation(.pauseTask(id: id)) { core in
      _ = try await core.pauseTask(id: id)
    }
  }

  /// Cancels a task occurrence. If the task repeats, the series continues
  /// with its next occurrence.
  public func cancelTask(id: LorvexTask.ID) async {
    await performMutation(.cancelTask(id: id)) { core in
      _ = try await core.cancelTask(id: id)
    }
  }

  /// Completes one of today's habits from the wrist. Done habits are no-ops.
  /// The optimistic progress bump lives in `applyOptimisticUpdate`, so it lands
  /// only after the command is durably journaled on the watch. A later terminal
  /// phone rejection remains visible in the delivery section.
  public func completeHabit(id: String) async {
    guard let index = habits.firstIndex(where: { $0.id == id }),
      !habits[index].isDoneToday
    else { return }
    do {
      let date = try await mutationLogicalDay()
      await performMutation(.completeHabit(id: id, date: date)) { core in
        _ = try await core.completeHabit(id: id, date: date)
      }
    } catch {
      failAction(error)
    }
  }

  /// Defers a task until tomorrow, which takes it off Today.
  public func deferTaskToTomorrow(id: LorvexTask.ID) async {
    do {
      let tomorrow = try await tomorrowDate()
      let plannedDate = LorvexDateFormatters.ymdUTC.string(from: tomorrow)
      await performMutation(.deferTaskToTomorrow(id: id, plannedDate: plannedDate)) { core in
        _ = try await core.deferTask(id: id, until: tomorrow)
      }
    } catch {
      failAction(error)
    }
  }

  /// Tomorrow relative to the materialized product day, anchored at UTC
  /// midnight for the planned-date storage convention.
  private func tomorrowDate() async throws -> Date {
    let day = try await mutationLogicalDay()
    guard
      let tomorrow = LorvexDateFormatters.ymdUTCAddingDays(day, days: 1),
      let date = LorvexDateFormatters.ymdUTC.date(from: tomorrow)
    else {
      throw LorvexCoreError.validation(
        field: "date", message: "The current logical day is invalid.")
    }
    return date
  }

  private func mutationLogicalDay() async throws -> String {
    switch backend {
    case .core(let core):
      if let logicalDayOverride { return logicalDayOverride }
      return try await core.getSessionContext().date
    case .snapshot:
      let instant = now()
      guard let logicalDay, let interval = snapshotDayInterval, interval.start <= instant, instant < interval.end else {
        throw LorvexCoreError.unsupportedOperation(
          "Refresh the watch snapshot before applying a day-scoped action.")
      }
      return logicalDay
    case .snapshotUnavailable:
      throw LorvexCoreError.unsupportedOperation(
        "A watch snapshot is required before applying a day-scoped action.")
    }
  }

  /// Creates an inbox task from a title the person has just confirmed, and
  /// says whether it was saved. Another action or a refresh may be running when
  /// the input sheet closes; the title waits for it instead of being dropped.
  /// A title that could not be saved stays in ``captureTitle``, where the
  /// capture page shows it with its button.
  public func addTask(titled title: String) async -> Bool {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return false }
    captureTitle = title
    let clock = ContinuousClock()
    let limit = clock.now + .seconds(10)
    while isLoading, clock.now < limit {
      do { try await clock.sleep(for: .milliseconds(50)) } catch { return false }
    }
    await captureTask()
    return captureTitle.isEmpty
  }

  /// Creates an inbox task from the watch quick-capture draft.
  public func captureTask() async {
    let trimmedTitle = captureTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTitle.isEmpty else { return }
    switch backend {
    case .core(let core):
      guard !isLoading else { return }
      isLoading = true
      error = nil
      defer { isLoading = false }
      do {
        _ = try await core.createTask(title: trimmedTitle, notes: "")
        captureTitle = ""
      } catch {
        failAction(error)
      }
    case .snapshot, .snapshotUnavailable:
      guard !isLoading else { return }
      guard let forwarder = mutationForwarder else {
        failAction(
          LorvexCoreError.unsupportedOperation(
            String(
              localized: "watch.error.capture_forwarder_required",
              defaultValue: "Open Lorvex on iPhone to capture new tasks.",
              table: "Localizable", bundle: WatchL10n.bundle)
          ))
        return
      }
      // The production forwarder returns only after the command is durably
      // journaled on the watch. Clear the draft and show a pending confirmation
      // after that persistence boundary — queueing is not application, and an
      // enqueue failure must leave the user's text intact.
      let pendingTitle = trimmedTitle
      isLoading = true
      error = nil
      defer { isLoading = false }
      do {
        try await forwarder.forward(.captureTask(title: pendingTitle))
        // The main actor can re-enter while awaiting persistence. Do not erase
        // newer text the user typed while the original title was being queued.
        if captureTitle.trimmingCharacters(in: .whitespacesAndNewlines) == pendingTitle {
          captureTitle = ""
        }
      } catch {
        failAction(error)
      }
    }
  }

  /// Records a failed action (``errorIsFromAction``).
  func failAction(_ error: Error) {
    self.error = error
    errorIsFromAction = true
  }

  // MARK: - Shared dispatch

  /// Dispatches a mutation through the writable core (direct path) or via the
  /// forwarder when the backend is read-only. Errors from either path are
  /// surfaced on `self.error`.
  func performMutation(
    _ mutation: LorvexWatchMutation,
    coreOperation: @escaping (any LorvexCoreServicing) async throws -> Void
  ) async {
    switch backend {
    case .core(let core):
      isLoading = true
      error = nil
      defer { isLoading = false }
      do {
        try await coreOperation(core)
        await refresh()
      } catch {
        failAction(error)
      }
    case .snapshot, .snapshotUnavailable:
      guard let forwarder = mutationForwarder else {
        failAction(
          LorvexCoreError.unsupportedOperation(
            String(
              localized: "watch.error.forwarder_required", defaultValue: "Open Lorvex on iPhone to apply this action.",
              table: "Localizable", bundle: WatchL10n.bundle)
          ))
        return
      }
      isLoading = true
      error = nil
      defer { isLoading = false }
      do {
        try await forwarder.forward(mutation)
        // A journal-backed forwarder publishes status for one projection of the
        // queued command. Lightweight forwarders only report enqueue completion.
        if !(forwarder is any LorvexWatchDeliveryManaging) {
          applyOptimisticUpdate(for: mutation)
        }
      } catch {
        failAction(error)
      }
    }
  }

}
