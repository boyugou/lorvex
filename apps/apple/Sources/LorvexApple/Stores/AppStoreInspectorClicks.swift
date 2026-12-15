import Foundation
import LorvexCore

/// A click on a task row or block, a habit card, or an event opens its subject
/// in the main window's inspector, or closes the inspector when that subject
/// is the one open, the same as the inspector's close button and Escape. The
/// second click of a double-click does nothing (``InspectorClickGate``).
///
/// A close the person makes slides the inspector out still showing its
/// subject, and the selection clears once it is out
/// (``MainWindowLayout/closeInspectorAfterSlide(on:close:)``). Until then the
/// subject counts as closed here: a click on it keeps it open. Opening the
/// subject again in another way (``inspectorDidOpen(_:)``), or a selection
/// that gives the inspector another subject in the meantime
/// (``inspectorSelectionDidMove()``), gives up the close, so what the person
/// opened stays.
extension AppStore {
  /// What the main window's inspector shows, from the selection: the task,
  /// the habit, or the event selected on Today or Calendar; nil when it
  /// shows nothing.
  var mainInspectorSubject: InspectorSubject? {
    if let selectedTaskID { return .task(selectedTaskID) }
    if let selectedHabitID { return .habit(selectedHabitID) }
    if inspectorCalendarEvent != nil, let id = selectedCalendarEventID { return .event(id) }
    return nil
  }

  /// Closes the inspector on `subject`, as its close button, Escape, and a
  /// second click on the subject do. Where the main window's inspector
  /// stands open on `subject` and the close is asked for in that window, it
  /// slides out still showing it and the selection clears once it is out;
  /// otherwise, as for a close asked for in another window that shares the
  /// selection, the selection clears at once.
  func closeInspector(on subject: InspectorSubject) {
    if mainInspectorSubject == subject, let mainWindowLayout,
      mainWindowLayout.closeInspectorAfterSlide(
        on: subject, close: { [weak self] in self?.finishClosingInspector(on: subject) })
    {
      return
    }
    clearSelection(of: subject)
  }

  /// Closes the main window's inspector on whatever it shows, as Escape
  /// does. Returns whether it showed anything.
  @discardableResult
  func closeOpenInspector() -> Bool {
    guard let subject = mainInspectorSubject else { return false }
    closeInspector(on: subject)
    return true
  }

  /// Takes note of the main window's sidebar showing or hiding in `layout`.
  /// On a screen without room for the sidebar beside the inspector, a sidebar
  /// the person brings back closes the inspector the way they close it
  /// themselves: it slides out showing its subject, which stays selected
  /// until it is out.
  func mainSidebarVisibilityDidChange(in layout: MainWindowLayout) {
    guard layout.sidebarVisibilityDidChange(inspectorOpen: isMainInspectorOpen) else { return }
    closeOpenInspector()
  }

  /// Gives up a close the person asked for once the selection gives the main
  /// window's inspector another subject: that subject is theirs, and the
  /// inspector opens on it once its slide out is over. The selection's
  /// observers call this when its value changes. A selection made in another
  /// window that leaves the main inspector's subject as it was, and a save
  /// that writes back the value it has, give up nothing.
  func inspectorSelectionDidMove() {
    guard let mainWindowLayout, let closing = mainWindowLayout.inspectorSubjectClosing,
      mainInspectorSubject != closing
    else { return }
    mainWindowLayout.cancelInspectorClose()
  }

  /// Gives up a close the person asked for on `subject` when they open it
  /// again before the inspector is out, in a way that writes the selection
  /// it already has: Return on its row, a click on its Calendar block.
  func inspectorDidOpen(_ subject: InspectorSubject) {
    guard mainWindowLayout?.inspectorSubjectClosing == subject else { return }
    mainWindowLayout?.cancelInspectorClose()
  }

  /// Opens task `id` with `open`, which each surface supplies because each
  /// selects a task its own way, or closes the inspector when that task is open.
  func toggleTaskInspector(_ id: LorvexTask.ID, open: () -> Void) {
    let subject = InspectorSubject.task(id)
    let closing = selectedTaskID == id && inspectorIsClosing(on: subject)
    let isOpen = selectedTaskID == id && !closing
    guard inspectorClickGate.admits(subject, isOpen: isOpen) else { return }
    if isOpen {
      closeInspector(on: subject)
    } else if closing {
      mainWindowLayout?.cancelInspectorClose()
    } else {
      open()
    }
  }

  /// Opens habit `id` in the inspector, or closes the inspector when that
  /// habit is open.
  func toggleHabitInspector(_ id: LorvexHabit.ID) {
    let subject = InspectorSubject.habit(id)
    let closing = selectedHabitID == id && inspectorIsClosing(on: subject)
    let isOpen = selectedHabitID == id && !closing
    guard inspectorClickGate.admits(subject, isOpen: isOpen) else { return }
    if isOpen {
      closeInspector(on: subject)
    } else if closing {
      mainWindowLayout?.cancelInspectorClose()
    } else {
      selectedHabitID = id
    }
  }

  /// Opens `event` in the inspector, or closes the inspector when it shows a
  /// copy of `event` (``CalendarTimelineEvent/containsDisplayCopy(id:)``).
  /// Backs Calendar's event blocks and Today's events.
  func toggleEventInspector(_ event: CalendarTimelineEvent) {
    let selected = selectedCalendarEventID.map(InspectorSubject.event)
    let showsEvent = event.containsDisplayCopy(id: selectedCalendarEventID)
    let closing = showsEvent && selected.map { inspectorIsClosing(on: $0) } == true
    let isOpen = showsEvent && !closing
    guard inspectorClickGate.admits(.event(event.id), isOpen: isOpen) else { return }
    if isOpen, let selected {
      closeInspector(on: selected)
    } else if closing {
      mainWindowLayout?.cancelInspectorClose()
    } else {
      selectCalendarEvent(event)
    }
  }

  /// Whether a close the person asked for is taking `subject` out of the
  /// main window's inspector.
  private func inspectorIsClosing(on subject: InspectorSubject) -> Bool {
    mainWindowLayout?.inspectorSubjectClosing == subject
  }

  /// Clears the selection of `subject`'s kind once the inspector has slid
  /// out. A close still pending then has seen no other subject selected
  /// (``inspectorSelectionDidMove()``), so that selection is the one the
  /// person closed, though an event's may since have moved to another copy
  /// of the same event, or out of the loaded timeline.
  private func finishClosingInspector(on subject: InspectorSubject) {
    switch subject {
    case .task: selectedTaskID = nil
    case .habit: selectedHabitID = nil
    case .event: clearSelectedCalendarEvent()
    }
  }

  private func clearSelection(of subject: InspectorSubject) {
    switch subject {
    case .task(let id): if selectedTaskID == id { selectedTaskID = nil }
    case .habit(let id): if selectedHabitID == id { selectedHabitID = nil }
    case .event(let id): if selectedCalendarEventID == id { clearSelectedCalendarEvent() }
    }
  }
}
