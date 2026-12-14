import Foundation
import LorvexCore

/// A click on a task row or block, a habit card, or an event opens its subject
/// in the main window's inspector, or closes the inspector when that subject
/// is the one open, the same as the inspector's close button. The second click
/// of a double-click does nothing (``InspectorClickGate``).
extension AppStore {
  /// Opens task `id` with `open`, which each surface supplies because each
  /// selects a task its own way, or closes the inspector when that task is open.
  func toggleTaskInspector(_ id: LorvexTask.ID, open: () -> Void) {
    let isOpen = selectedTaskID == id
    guard inspectorClickGate.admits(.task(id), isOpen: isOpen) else { return }
    if isOpen {
      selectedTaskID = nil
    } else {
      open()
    }
  }

  /// Opens habit `id` in the inspector, or closes the inspector when that
  /// habit is open.
  func toggleHabitInspector(_ id: LorvexHabit.ID) {
    let isOpen = selectedHabitID == id
    guard inspectorClickGate.admits(.habit(id), isOpen: isOpen) else { return }
    selectedHabitID = isOpen ? nil : id
  }
}
