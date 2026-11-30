#if os(macOS)
  import Dispatch
  import notify

  /// Only the Assistant settings pane needs to reload when the helper records
  /// client activity. The notification carries no client or planner data.
  public enum AssistantSessionChanges {
    private static let name = LorvexProductMetadata.appGroupIdentifier + ".assistantSessionsChanged"

    public static func post() {
      notify_post(name)
    }

    /// Subscribe before the initial read, and keep one pending refresh if
    /// another client connects while the pane is reading.
    @MainActor
    public static func observe(_ refresh: @MainActor () async -> Void) async {
      let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
      var token: Int32 = 0
      let status = notify_register_dispatch(name, &token, .main) { _ in continuation.yield(()) }
      defer {
        if status == NOTIFY_STATUS_OK { notify_cancel(token) }
        continuation.finish()
      }
      await refresh()
      guard status == NOTIFY_STATUS_OK else { return }
      for await _ in stream {
        guard !Task.isCancelled else { return }
        await refresh()
      }
    }
  }
#endif
