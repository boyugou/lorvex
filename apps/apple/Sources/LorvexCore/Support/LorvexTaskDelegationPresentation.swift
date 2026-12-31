import SwiftUI

/// What a task row and a task's detail say about the task's hand-off to the
/// person's assistant (``LorvexTaskDelegation``): "With assistant" while the
/// assistant holds it, "Assistant replied" once the assistant handed it back.
///
/// Both read with the `sparkles` glyph, the mark of the assistant's voice.
/// Only a reply asks something of the person, so only it takes the accent; a
/// task the assistant still holds reads in the neutral secondary style. Each
/// surface supplies the words from its own string catalog.
public enum LorvexTaskDelegationMarker: Equatable, Sendable {
  /// The assistant holds the task; nothing waits on the person.
  case withAssistant
  /// The assistant handed the task back with a result; it waits for the person.
  case assistantReplied

  /// The marker `task` shows, or nil when it shows none: the task is the
  /// person's own, or it is no longer open work (done, cancelled, parked in
  /// Someday, or in the Trash), where a hand-off asks nothing of anyone.
  public init?(task: LorvexTask) {
    guard task.status.isActionable, task.archivedAt == nil, let delegation = task.delegation
    else { return nil }
    switch delegation.state {
    case .assistant: self = .withAssistant
    case .returned: self = .assistantReplied
    }
  }

  /// The glyph that leads the marker's words.
  public static let systemImage = "sparkles"

  /// Whether the marker asks for the person's attention.
  public var asksForAttention: Bool { self == .assistantReplied }

  /// The color of the glyph and the words.
  public var tint: Color {
    asksForAttention ? LorvexDesign.Palette.accent : LorvexDesign.Palette.neutral
  }
}

/// Carries the same status through the proposal, the saved schedule, and
/// the calendar. Keep the full wording for accessibility even in narrow lanes.
public struct ScheduleHandoff: Sendable {
  public let marker: LorvexTaskDelegationMarker
  public let text: String

  public init?(task: LorvexTask, label: (LorvexTaskDelegationMarker) -> String) {
    guard let marker = LorvexTaskDelegationMarker(task: task) else { return nil }
    self.init(marker: marker, label: label)
  }

  public init(marker: LorvexTaskDelegationMarker, label: (LorvexTaskDelegationMarker) -> String) {
    self.marker = marker
    self.text = label(marker)
  }

  @MainActor public var caption: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xxs) {
      symbol
      Text(text)
    }
    .font(LorvexDesign.Typography.tertiaryText)
    .foregroundStyle(marker.tint)
  }

  @MainActor public var symbol: some View {
    Image(systemName: LorvexTaskDelegationMarker.systemImage)
      .foregroundStyle(marker.tint)
      .accessibilityHidden(true)
  }

  @MainActor public var calendarCaption: some View {
    ViewThatFits(in: .horizontal) {
      caption.lineLimit(1)
      symbol.font(LorvexDesign.Typography.tertiaryText)
    }
  }
}

extension LorvexTask {
  /// Keep the original instruction separate from assistant-maintained notes.
  /// A return can leave an older note in place, so it has no implied author date.
  public var visibleHandoffRequest: String? {
    guard LorvexTaskDelegationMarker(task: self) != nil,
      let request = delegation?.request?.trimmingCharacters(in: .whitespacesAndNewlines),
      !request.isEmpty, request != title
    else { return nil }
    return request
  }
}

/// A snapshot to consult when composing a follow-up. No earlier instruction
/// or assistant note is part of the new request unless the person types it.
public struct HandoffReference: Equatable, Sendable {
  public let request: String?
  public let notes: String?

  public init?(_ task: LorvexTask) {
    guard LorvexTaskDelegationMarker(task: task) == .assistantReplied else { return nil }
    request = task.visibleHandoffRequest
    let text = task.aiNotes?.trimmingCharacters(in: .whitespacesAndNewlines)
    notes = text?.isEmpty == false ? text : nil
    if request == nil, notes == nil { return nil }
  }
}

/// What the person can do about a task's hand-off to the assistant, offered
/// beside Complete and Defer in a task's menus.
public enum LorvexTaskDelegationAction: Hashable, Sendable {
  /// Hand the task to the assistant, or hand a task it returned over again.
  case handToAssistant
  /// Stop waiting for the assistant.
  case takeBack
  /// Acknowledge a reply without completing the task.
  case markRead

  public static func available(for task: LorvexTask) -> [Self] {
    guard task.status.isActionable, task.archivedAt == nil else { return [] }
    switch task.delegation?.state {
    case nil: return [.handToAssistant]
    case .assistant: return [.takeBack]
    case .returned: return [.markRead, .handToAssistant]
    }
  }

  public var identifier: String {
    switch self {
    case .handToAssistant: "handToAssistant"
    case .takeBack: "takeBack"
    case .markRead: "markRead"
    }
  }

  public var systemImage: String {
    switch self {
    case .handToAssistant: LorvexTaskDelegationMarker.systemImage
    case .takeBack: "arrow.uturn.backward"
    case .markRead: "envelope.open"
    }
  }

  public static var markReadTitle: String {
    String(localized: "handoff.mark_read", defaultValue: "Mark as Read", bundle: CoreL10n.bundle)
  }
}
