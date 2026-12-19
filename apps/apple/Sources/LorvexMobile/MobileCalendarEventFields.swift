import LorvexCore
import SwiftUI

/// Creation and editing use the same fields and keyboard order. Their save,
/// recurrence scope and deletion actions stay with the presenting sheet.
struct MobileCalendarEventFields: View {
  @Binding var draft: MobileCalendarDraft
  let idPrefix: String
  var event: CalendarTimelineEvent?
  let submit: () -> Void

  private enum Field { case title, location, notes }
  @FocusState private var focusedField: Field?

  var body: some View {
    Section {
      TextField(
        String(
          localized: "calendar.field.title", defaultValue: "Title", table: "Localizable",
          bundle: MobileL10n.bundle), text: $draft.title, axis: .vertical
      )
      .font(.title3.weight(.semibold))
      .lineLimit(1...)
      .focused($focusedField, equals: .title)
      .submitLabel(.next)
      .onSubmit { focusedField = .location }
      .accessibilityIdentifier("\(idPrefix).title")

      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "mappin.and.ellipse")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        TextField(
          String(
            localized: "calendar.field.location", defaultValue: "Location", table: "Localizable",
            bundle: MobileL10n.bundle), text: $draft.location
        )
        .focused($focusedField, equals: .location)
        .submitLabel(.next)
        .onSubmit { focusedField = .notes }
        .accessibilityIdentifier("\(idPrefix).location")
      }
    }
    Section {
      MobileCalendarEventTimingRows(timing: $draft.timing, idPrefix: idPrefix, event: event)
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
    }
    if let event, event.hasRecurrenceRow {
      Section(MobileCalendarEventCopy.repeats) {
        MobileCalendarRecurrenceSummary(event: event)
      }
    }
    Section {
      TextField(
        String(
          localized: "calendar.field.notes", defaultValue: "Notes", table: "Localizable",
          bundle: MobileL10n.bundle), text: $draft.notes, axis: .vertical
      )
      .lineLimit(3...6)
      .focused($focusedField, equals: .notes)
      .submitLabel(.done)
      .onSubmit(submit)
      .accessibilityIdentifier("\(idPrefix).notes")
    }
  }
}
