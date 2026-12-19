import Foundation

enum MobileSuggestionCopy {
  static var label: String {
    String(
      localized: "today.task_suggestions.label", defaultValue: "Assistant suggestions",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var updated: String {
    String(
      localized: "today.task_suggestions.updated", defaultValue: "Updated",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var apply: String {
    String(
      localized: "suggestion.deadline.apply", defaultValue: "Update due date",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var plan: String {
    String(
      localized: "suggestion.deadline.plan", defaultValue: "Plan unchanged",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var conflict: String {
    String(
      localized: "suggestion.deadline.conflict", defaultValue: "Your plan falls after the new due date.",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var stale: String {
    String(
      localized: "suggestion.deadline.stale", defaultValue: "This suggestion is out of date. Nothing changed.",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var match: String {
    String(
      localized: "suggestion.match.title", defaultValue: "A task with this title already exists",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var keep: String {
    String(
      localized: "suggestion.match.keep", defaultValue: "Keep existing",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var separate: String {
    String(
      localized: "suggestion.match.separate", defaultValue: "Add separately",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var once: String {
    String(
      localized: "suggestion.match.once", defaultValue: "One-time task",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var edits: String {
    String(
      localized: "suggestion.revision.edits", defaultValue: "Your edits",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var latest: String {
    String(
      localized: "suggestion.revision.latest", defaultValue: "Use update only",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var carry: String {
    String(
      localized: "suggestion.revision.carry", defaultValue: "Keep my edits",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var unavailable: String {
    String(
      localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var add: String {
    String(
      localized: "common.add", defaultValue: "Add",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var cancel: String {
    String(
      localized: "common.cancel", defaultValue: "Cancel",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var done: String {
    String(
      localized: "common.done", defaultValue: "Done",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var remove: String {
    String(
      localized: "recurrence.remove", defaultValue: "Remove",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var discard: String {
    String(
      localized: "capture.discard", defaultValue: "Discard",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var dismiss: String {
    String(
      localized: "suggestion.alert.decline", defaultValue: "Decline",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var notes: String {
    String(
      localized: "task_detail.notes.title", defaultValue: "Notes",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var noDate: String {
    String(
      localized: "task_detail.picker.no_date", defaultValue: "No Date",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var completed: String {
    String(
      localized: "tasks.scope.completed", defaultValue: "Completed",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var task: String {
    String(
      localized: "detail.task", defaultValue: "Task",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
  static var reminders: String {
    String(
      localized: "task_detail.section.reminders", defaultValue: "Reminders",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
}

#if DEBUG
  extension MobileSuggestionCopy {
    static var queued: String {
      String(
        localized: "suggestion.delivery.queued", defaultValue: "Waiting for iCloud",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    static var confirming: String {
      String(
        localized: "suggestion.delivery.confirming", defaultValue: "Checking your decision",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    static var savedEdits: String {
      String(
        localized: "suggestion.delivery.savedEdits", defaultValue: "Your edits are saved on this device",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    static var addedElsewhere: String {
      String(
        localized: "suggestion.delivery.addedElsewhere", defaultValue: "Added on another device",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    static var dismissedElsewhere: String {
      String(
        localized: "suggestion.delivery.dismissedElsewhere", defaultValue: "Dismissed on another device",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    static var withdrawn: String {
      String(
        localized: "suggestion.delivery.withdrawn", defaultValue: "Suggestion withdrawn",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    static var retry: String {
      String(
        localized: "common.try_again", defaultValue: "Try Again",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }
#endif

#if DEBUG
  extension MobileSuggestionCopy {
    static var addInbox: String {
      String(
        localized: "suggestion.alert.add", defaultValue: "Add to Inbox",
        table: "Localizable", bundle: MobileL10n.bundle)
    }

    static var openSuggestions: String {
      String(
        localized: "suggestion.alert.review", defaultValue: "Open Lorvex to review new suggestions.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }
#endif
