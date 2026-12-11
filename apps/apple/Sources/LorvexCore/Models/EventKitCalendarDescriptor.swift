import Foundation

public struct EventKitCalendarDescriptor: Identifiable, Sendable, Equatable {
  public let id: String
  public let title: String
  public let sourceTitle: String?
  /// The calendar's own color as `#RRGGBB`, for a color dot beside its title in
  /// the event form's calendar picker. `nil` when EventKit reports no color (or
  /// the descriptor is for a surface that doesn't display one, e.g. the mirror
  /// include/exclude settings list).
  public let colorHex: String?

  public init(id: String, title: String, sourceTitle: String?, colorHex: String? = nil) {
    self.id = id
    self.title = title
    self.sourceTitle = sourceTitle
    self.colorHex = colorHex
  }
}

extension Array where Element == EventKitCalendarDescriptor {
  /// The calendars grouped by their source (the account or the device that
  /// holds them), in the order each source first appears. A calendar with no
  /// source name goes in a group of its own whose `source` is nil.
  public func groupedBySource() -> [(source: String?, calendars: [EventKitCalendarDescriptor])] {
    var order: [String?] = []
    var groups: [String?: [EventKitCalendarDescriptor]] = [:]
    for calendar in self {
      let source = calendar.sourceTitle.flatMap { $0.isEmpty ? nil : $0 }
      if groups[source] == nil { order.append(source) }
      groups[source, default: []].append(calendar)
    }
    return order.map { ($0, groups[$0] ?? []) }
  }

  /// The title to show for `calendar` in a list of these calendars: its title,
  /// followed by its source when another calendar has the same title, so two
  /// calendars called "Calendar" in different accounts read apart.
  public func displayTitle(of calendar: EventKitCalendarDescriptor) -> String {
    guard filter({ $0.title == calendar.title }).count > 1,
      let source = calendar.sourceTitle, !source.isEmpty
    else { return calendar.title }
    return "\(calendar.title) · \(source)"
  }
}
