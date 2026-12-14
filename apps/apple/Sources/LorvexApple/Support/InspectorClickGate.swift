import AppKit
import LorvexCore

/// What a click on a row, block or card shows in the main window's inspector.
enum InspectorClickSubject: Hashable {
  case task(LorvexTask.ID)
  case habit(LorvexHabit.ID)
  case event(CalendarTimelineEvent.ID)
}

/// Tells a click that opens or closes an inspector from the second click of a
/// double-click.
///
/// A click on a task, habit or event opens its inspector, or closes the
/// inspector when that subject is the one open, so the two clicks of a
/// double-click would slide the inspector open and shut again. A request is
/// the second click of a double-click when it names the same subject as the
/// request before it, comes within the system's double-click interval of that
/// request, and finds the subject open or closed just as the last admitted
/// request left it. ``admits(_:isOpen:)`` returns false for it, and the first
/// click's result stands: a double-click on a closed subject leaves it open,
/// and on the open subject leaves it closed. Every other request is admitted:
/// one on another subject, so a quick click on the next row still moves the
/// selection, and one on a subject that something else, such as Escape or the
/// inspector's close button, opened or closed in between. Each request,
/// admitted or not, starts the interval again, so the later clicks of a
/// triple-click do nothing either.
struct InspectorClickGate {
  /// Seconds on a clock that only moves forward.
  var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  /// The longest time between the two clicks of a double-click, in seconds.
  var interval: () -> TimeInterval = { NSEvent.doubleClickInterval }

  private var last: (subject: InspectorClickSubject, time: TimeInterval, leftOpen: Bool)?

  /// Whether a click on `subject` should open or close its inspector.
  /// `isOpen` says whether the inspector shows `subject` now.
  mutating func admits(_ subject: InspectorClickSubject, isOpen: Bool) -> Bool {
    let time = now()
    if let last, last.subject == subject, isOpen == last.leftOpen,
      time >= last.time, time - last.time < interval()
    {
      self.last?.time = time
      return false
    }
    last = (subject, time, !isOpen)
    return true
  }
}
