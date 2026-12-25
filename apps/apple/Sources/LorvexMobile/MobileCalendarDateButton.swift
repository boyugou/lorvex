import LorvexCore
import SwiftUI

/// A calendar title always browses dates. Folding the month and switching
/// the week to a list are separate actions at the trailing edge.
struct MobileCalendarDateButton: View {
  let title: String
  var compactTitle: String? = nil
  let selectedDay: Date
  let today: Date
  let choose: (Date) -> Void
  @State private var browsing = false

  var body: some View {
    Button {
      browsing = true
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Group {
          if let compactTitle {
            ViewThatFits(in: .horizontal) {
              Text(verbatim: title).fixedSize()
              Text(verbatim: compactTitle)
            }
          } else {
            Text(verbatim: title)
          }
        }
        .font(LorvexDesign.Typography.sectionHeader)
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        Image(systemName: "chevron.down")
          .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(.isHeader)
    .sheet(isPresented: $browsing) {
      CalendarDayBrowser(selectedDay: selectedDay, today: today, choose: choose)
    }
  }
}

private struct CalendarDayBrowser: View {
  @Environment(\.dismiss) private var dismiss
  @State private var draft: Date
  let span: MobileCalendarSpan
  let choose: (Date) -> Void

  init(selectedDay: Date, today: Date, choose: @escaping (Date) -> Void) {
    let bounds = MobileCalendarSpan(today: today, calendar: .current)
    span = bounds
    _draft = State(initialValue: bounds.day(selectedDay))
    self.choose = choose
  }

  var body: some View {
    let title = String(
      localized: "task_edit.date", defaultValue: "Date", table: "Localizable", bundle: MobileL10n.bundle)
    NavigationStack {
      ScrollView {
        VStack(spacing: LorvexDesign.Spacing.s) {
          Text(
            LorvexDateFormatters.string(draft, template: "yMMMMEEEEd", timeZone: Calendar.current.timeZone),
            serifVoice: .panelSentence
          )
          .multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("mobileCalendar.date.preview")
          // native-picker-editor: browse months and years without paging the live calendar.
          DatePicker(title, selection: $draft, in: span.days, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.calendar, Calendar.current)
            .environment(\.timeZone, Calendar.current.timeZone)
        }
        .mobilePageMargins()
      }
      .mobileSheetTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: MobileL10n.bundle)
          ) { dismiss() }
          .accessibilityIdentifier("mobileCalendar.date.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(MobileTaskFieldCopy.done) {
            dismiss()
            choose(Calendar.current.startOfDay(for: draft))
          }
          .accessibilityIdentifier("mobileCalendar.date.done")
        }
      }
    }
    .mobileCompactEditorSheetPresentation(cardHeight: 520)
  }
}
