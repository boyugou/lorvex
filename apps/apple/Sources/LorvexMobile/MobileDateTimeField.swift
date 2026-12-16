import LorvexCore
import SwiftUI

/// The value stays readable in a form. Only the open editor occupies space for
/// the calendar or clock. The caller's binding owns validation and persistence.
struct MobileDateTimeField: View {
  let title: String
  @Binding var selection: Date
  let bounds: ClosedRange<Date>
  let components: DatePickerComponents
  let inlineValue: Bool
  /// The surrounding row can supply a visible symbol. Keep the name for VoiceOver.
  let showsTitle: Bool

  @Environment(\.calendar) private var calendar
  @Environment(\.timeZone) private var timeZone
  @State private var editing = false

  init(
    _ title: String, selection: Binding<Date>,
    in bounds: ClosedRange<Date> = .distantPast ... .distantFuture,
    displayedComponents: DatePickerComponents, inlineValue: Bool = false, showsTitle: Bool = true
  ) {
    self.title = title
    _selection = selection
    self.bounds = bounds
    self.inlineValue = inlineValue
    self.showsTitle = showsTitle
    components = displayedComponents
  }

  var body: some View {
    Button {
      editing = true
    } label: {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          if showsTitle {
            Text(title).fixedSize()
            Spacer(minLength: LorvexDesign.Spacing.xs)
          }
          if inlineValue {
            Text(valueText).foregroundStyle(.tint).fixedSize()
          } else {
            Label(valueText, systemImage: components.contains(.date) ? "calendar" : "clock")
              .font(LorvexDesign.Typography.secondaryText)
              .padding(.horizontal, LorvexDesign.Spacing.s)
              .padding(.vertical, LorvexDesign.Spacing.xs)
              .background(.quaternary, in: Capsule())
              .fixedSize()
          }
        }
        // Avoid squeezing a year between the field label and a capsule.
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          if showsTitle { Text(title) }
          Group {
            if components.contains(.date) && components.contains(.hourAndMinute) {
              Text(LorvexDateFormatters.string(selection, dateStyle: .medium, timeZone: timeZone))
              Text(TaskReminderDateTime.displayTimeString(from: selection, timeZone: timeZone))
            } else {
              Text(valueText)
            }
          }
          .foregroundStyle(.tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      // Keep the Form row at its content height. The editor has its own
      // preferred presentation height and must not expand the closed row.
      .frame(maxWidth: showsTitle ? nil : .infinity, minHeight: 44, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .foregroundStyle(.primary)
    .accessibilityLabel(title)
    .accessibilityValue(valueText)
    .popover(isPresented: $editing) {
      #if os(iOS)
        let height: CGFloat = components.contains(.date) ? 520 : 320
        ScrollView { editorContent }
          .scrollBounceBehavior(.basedOnSize)
          .frame(idealWidth: 360, idealHeight: height)
          .presentationCompactAdaptation(.sheet)
          .mobileCompactEditorSheetPresentation(cardHeight: height)
      #else
        editorContent
      #endif
    }
  }

  private var editorContent: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      HStack {
        Text(title).font(.headline)
        Spacer()
        Button(MobileTaskFieldCopy.done) { editing = false }
      }
      if components == .date {
        HStack(spacing: LorvexDesign.Spacing.s) {
          quickDay(MobileCaptureCopy.today, offset: 0)
          quickDay(MobileCaptureCopy.tomorrow, offset: 1)
        }
      }
      editor
        .labelsHidden()
        .accessibilityLabel(title)
    }
    .padding()
    .lorvexClockLocale()
  }

  private var valueText: String {
    if components == .date {
      return LorvexDateFormatters.string(selection, dateStyle: .medium, timeZone: timeZone)
    }
    if components == .hourAndMinute {
      return TaskReminderDateTime.displayTimeString(from: selection, timeZone: timeZone)
    }
    return LorvexDateFormatters.dayAndClockTime(selection, timeZone: timeZone)
  }

  @ViewBuilder
  private var editor: some View {
    // native-picker-editor: VoiceOver and locale-aware calendar and clock editing.
    let picker = DatePicker(
      title, selection: $selection, in: bounds, displayedComponents: components)
    #if os(iOS)
      if components == .hourAndMinute {
        picker.datePickerStyle(.wheel)
      } else {
        picker.datePickerStyle(.graphical)
      }
    #else
      picker
    #endif
  }

  @ViewBuilder
  private func quickDay(_ label: String, offset: Int) -> some View {
    var localCalendar: Calendar {
      var local = calendar
      local.timeZone = timeZone
      return local
    }
    if let day = localCalendar.date(
      byAdding: .day, value: offset, to: localCalendar.startOfDay(for: Date())),
      bounds.contains(day)
    {
      MobileFieldChip(title: label, isSelected: localCalendar.isDate(day, inSameDayAs: selection)) {
        selection = day
        editing = false
      }
    }
  }
}
