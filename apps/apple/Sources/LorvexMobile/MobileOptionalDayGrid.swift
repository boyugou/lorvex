#if os(iOS)
  import LorvexCore
  import SwiftUI

  /// One optional local day. Tapping a selected date clears it.
  struct MobileOptionalDayGrid: View {
    let title: String
    let selection: Date?
    let calendar: Calendar
    let choose: (Date?) -> Void

    var body: some View {
      // native-picker-editor: Show no selection until a day is chosen.
      MultiDatePicker(
        selection: Binding(
          get: { LorvexTaskFieldChoices.calendarSelection(for: selection, calendar: calendar) },
          set: { days in
            choose(
              LorvexTaskFieldChoices.day(
                afterSelecting: days, replacing: selection, calendar: calendar))
          })
      ) {
        Text(title)
      }
      .environment(\.calendar, calendar)
    }
  }
#endif
