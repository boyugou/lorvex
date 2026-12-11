import LorvexCore
import SwiftUI

/// The calendars of a picker menu, listed under the name of the source that
/// keeps each when they come from more than one, so two calendars with the
/// same title are told apart by where they are kept. From a single source they
/// are one plain list.
struct EventKitCalendarMenuGroups<Option: View>: View {
  let calendars: [EventKitCalendarDescriptor]
  @ViewBuilder let option: (EventKitCalendarDescriptor) -> Option

  var body: some View {
    let groups = calendars.groupedBySource()
    if groups.count > 1 {
      ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
        Section(group.source ?? "") {
          ForEach(group.calendars) { calendar in option(calendar) }
        }
      }
    } else {
      ForEach(calendars) { calendar in option(calendar) }
    }
  }
}
