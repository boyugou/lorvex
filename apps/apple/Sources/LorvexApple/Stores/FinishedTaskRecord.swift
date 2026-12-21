import LorvexCore

/// The tasks a completion or a cancellation finished, as they stood before it,
/// so ⌘Z can put them back whole. A reference: on Today the undo is registered
/// as the row shows done, before the write that reads them runs, and the undo
/// waits for that write.
@MainActor
final class FinishedTaskRecord {
  var tasks: [LorvexTask] = []
}
