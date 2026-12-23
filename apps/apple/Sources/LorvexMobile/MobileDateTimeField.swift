import LorvexCore
import SwiftUI

/// The value stays readable in a form. Only the open editor occupies space for
/// the calendar or clock. The caller's binding owns validation and persistence.
struct MobileDateTimeField: View {
  let title: String
  @Binding var selection: Date
  let bounds: ClosedRange<Date>
  let components: DatePickerComponents
  /// The surrounding row can supply a visible symbol. Keep the name for VoiceOver.
  let showsTitle: Bool

  @Environment(\.calendar) private var calendar
  @Environment(\.timeZone) private var timeZone
  @State private var editing = false

  init(
    _ title: String, selection: Binding<Date>,
    in bounds: ClosedRange<Date> = .distantPast ... .distantFuture,
    displayedComponents: DatePickerComponents, showsTitle: Bool = true
  ) {
    self.title = title
    _selection = selection
    self.bounds = bounds
    self.showsTitle = showsTitle
    components = displayedComponents
  }

  var body: some View {
    Button {
      editing = true
    } label: {
      MobileDateTimeLabel(
        title: showsTitle ? title : nil, value: valueText,
        dayAndTime: components.contains(.date) && components.contains(.hourAndMinute)
          ? (
            LorvexDateFormatters.string(selection, dateStyle: .medium, timeZone: timeZone),
            TaskReminderDateTime.displayTimeString(from: selection, timeZone: timeZone)
          ) : nil)
    }
    .buttonStyle(.borderless)
    .padding(.vertical, -MobileDateTimeLabel.tapOutset)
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

/// Form rows can restyle a Label as an icon, hiding the actual date.
/// A date is always text. Give it a separate line before squeezing it.
struct MobileDateTimeLabel: View {
  let title: String?
  let value: String
  var dayAndTime: (String, String)? = nil

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: LorvexDesign.Spacing.s) {
        if let title {
          Text(title).fixedSize()
          Spacer(minLength: LorvexDesign.Spacing.xs)
        }
        Text(value).foregroundStyle(.tint).fixedSize()
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        if let title { Text(title) }
        Group {
          if let (day, time) = dayAndTime {
            Text(day)
            Text(time)
          } else {
            Text(value)
          }
        }
        .foregroundStyle(.tint)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .multilineTextAlignment(.leading)
    .lineLimit(nil)
    .frame(maxWidth: .infinity, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.vertical, Self.tapOutset)
    .frame(minHeight: 44)
    .contentShape(Rectangle())
  }

  /// Makes one line of text a 44 pt target. The field takes it back outside
  /// its button, so the form row stays as tall as its neighbors.
  static let tapOutset: CGFloat = 12
}
