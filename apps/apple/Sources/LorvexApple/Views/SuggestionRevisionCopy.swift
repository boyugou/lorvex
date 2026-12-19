import Foundation

enum SuggestionRevisionCopy {
  static var updated: String {
    String(
      localized: "today.task_suggestions.updated", defaultValue: "Updated",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  static var stale: String {
    String(
      localized: "today.task_suggestions.stale", defaultValue: "This suggestion is out of date. No task was added.",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
