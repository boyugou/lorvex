import Foundation
import LorvexCore

public enum MobileTaskDisplayText {
  /// The words of the facts line under a task's title.
  static var facts: LorvexTaskFactWords {
    .init(started: started, blocked: blocked, handoff: delegation, hiddenUntil: hiddenUntil)
  }

  /// The word for a task whose status is in progress.
  static var started: String {
    String(localized: "task.row.started", defaultValue: "Started", table: "Localizable", bundle: MobileL10n.bundle)
  }

  /// "Hidden until Oct 3": the day a task set aside until then comes back.
  static func hiddenUntil(_ day: String) -> String {
    String(
      format: String(
        localized: "task.row.hidden_until", defaultValue: "Hidden until %@", table: "Localizable",
        bundle: MobileL10n.bundle),
      day)
  }

  /// The word for a task whose dependencies are still open.
  public static var blocked: String {
    String(
      localized: "task.status.blocked", defaultValue: "Blocked", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  /// The words of a task's hand-off marker, on its row and in its detail.
  public static func delegation(_ marker: LorvexTaskDelegationMarker) -> String {
    switch marker {
    case .withAssistant:
      String(
        localized: "task.delegation.with_assistant", defaultValue: "With assistant",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .assistantReplied:
      String(
        localized: "task.delegation.assistant_replied", defaultValue: "Assistant replied",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }
}
