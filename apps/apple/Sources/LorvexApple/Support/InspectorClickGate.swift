import AppKit
import LorvexCore

/// What the main window's inspector shows, and what a click on a row, block
/// or card opens there: a task, a habit, or an event.
enum InspectorSubject: Hashable {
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
///
/// Return and Space on a focused row run the same action through
/// ``View/lorvexKeyboardActivation(focusRingCornerRadius:_:)``, which runs it
/// inside ``pressingKey(_:)``; the gate admits those without counting them, so
/// a key pressed twice opens and closes. A VoiceOver activation is judged as a
/// click.
struct InspectorClickGate {
  /// Seconds on the clock `NSEvent.timestamp` counts on: the time of the mouse
  /// click being handled, so a click handled late behind other main-thread
  /// work keeps its own time, and otherwise the time now. A click more than a
  /// second old is not the one being handled: an activation that brings no
  /// event of its own, such as VoiceOver's, finds the last click still
  /// current, and reading its time would join every such activation to it.
  var now: @MainActor () -> TimeInterval = {
    let uptime = ProcessInfo.processInfo.systemUptime
    if let event = NSApp?.currentEvent,
      event.type == .leftMouseUp || event.type == .leftMouseDown,
      uptime - event.timestamp < 1
    {
      return event.timestamp
    }
    return uptime
  }
  /// The longest time between the two clicks of a double-click, in seconds.
  var interval: () -> TimeInterval = { NSEvent.doubleClickInterval }

  private var last: (subject: InspectorSubject, time: TimeInterval, leftOpen: Bool)?

  /// Whether a request to open or close `subject`'s inspector should be
  /// carried out. `isOpen` says whether the inspector shows `subject` now.
  @MainActor
  mutating func admits(_ subject: InspectorSubject, isOpen: Bool) -> Bool {
    if Self.isPressingKey { return true }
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

  @MainActor private static var isPressingKey = false

  /// Runs `action`, a key press's activation of a row, so that the gate
  /// admits every request it makes without counting it as a click.
  @MainActor
  static func pressingKey(_ action: () -> Void) {
    isPressingKey = true
    defer { isPressingKey = false }
    action()
  }
}
