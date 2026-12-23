import Foundation

enum AssistantEditCopy {
  static var title: String {
    String(
      localized: "assistant.task_edits.title", defaultValue: "Assistant Task Edits",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  static var before: String {
    String(
      localized: "assistant.task_edits.before", defaultValue: "Before",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  static var keep: String {
    String(
      localized: "assistant.task_edits.keep", defaultValue: "Keep Current",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  static var empty: String {
    String(
      localized: "assistant.task_edits.empty", defaultValue: "No recent assistant task edits on this Mac.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  static var unavailable: String {
    String(
      localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  static var undone: String {
    String(
      localized: "assistant.task_edits.undone", defaultValue: "Undone",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  static var stale: String {
    String(
      localized: "assistant.task_edits.stale", defaultValue: "The task changed. Review it again.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
