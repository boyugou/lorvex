import LorvexCore
import SwiftUI

/// A date remains local to this sheet until Done. In Week it names the
/// last day of the review, regardless of which weekday starts the calendar.
struct MobileReviewDatePicker: View {
  let mode: MobileReviewMode
  let today: String
  let select: (String) -> Void
  @State private var picked: Date
  @Environment(\.dismiss) private var dismiss

  init(mode: MobileReviewMode, date: String, today: String, select: @escaping (String) -> Void) {
    self.mode = mode
    self.today = today
    self.select = select
    let format = LorvexDateFormatters.ymdUTC
    _picked = State(initialValue: format.date(from: date) ?? format.date(from: today) ?? Date())
  }

  private var title: String {
    mode == .weekly
      ? String(
        localized: "review.week.ending", defaultValue: "Week Ending", table: "Localizable", bundle: MobileL10n.bundle)
      : String(localized: "task_edit.date", defaultValue: "Date", table: "Localizable", bundle: MobileL10n.bundle)
  }

  var body: some View {
    let selected = LorvexDateFormatters.ymdUTC.string(from: picked)
    let upperBound = LorvexDateFormatters.ymdUTC.date(from: today) ?? Date()
    NavigationStack {
      ScrollView {
        VStack(spacing: LorvexDesign.Spacing.s) {
          if mode == .weekly {
            Text(MobileReviewCalmCopy.weekHeading(endingOn: selected, today: today), serifVoice: .panelSentence)
              .multilineTextAlignment(.center)
              .accessibilityAddTraits(.isHeader)
              .accessibilityIdentifier("review.week.preview")
          }
          // native-picker-editor: browse review days in the floating storage calendar.
          DatePicker(title, selection: $picked, in: ...upperBound, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.calendar, LorvexDateFormatters.gregorianCalendar(timeZone: .gmt))
            .environment(\.timeZone, .gmt)
            .accessibilityIdentifier(mode == .weekly ? "review.week.picker" : "review.day.picker")
        }
        .mobilePageMargins()
      }
      .mobileSheetTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: MobileL10n.bundle)
          ) {
            dismiss()
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(MobileTaskFieldCopy.done) {
            dismiss()
            select(selected)
          }
          .mobileConfirmShortcut()
        }
      }
    }
    .mobileCompactEditorSheetPresentation(cardHeight: mode == .weekly ? 520 : 460)
  }
}
