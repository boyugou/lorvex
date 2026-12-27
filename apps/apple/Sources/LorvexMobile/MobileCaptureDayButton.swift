import LorvexCore
import SwiftUI

/// Keep the field name visible as its value changes. Only editors get a disclosure mark.
struct MobileCaptureOption: View {
  let header: String
  let title: String
  let symbol: String
  let tint: Color
  let isEmpty: Bool

  init(header: String, title: String, icon: String? = nil, fallback: String, tint: Color, isEmpty: Bool = false) {
    self.header = header
    self.title = title
    self.symbol = LorvexSymbol.name(for: icon, fallback: fallback)
    self.tint = tint
    self.isEmpty = isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
        Text(header)
        Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(.secondary)
      Text(userContent: title)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(isEmpty ? Color.secondary : Color.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    .contentShape(Rectangle())
  }
}

struct MobileCaptureDayButton: View {
  /// The persisted day is expressed at UTC midnight. Only the month grid
  /// uses the local time zone.
  @Binding var selection: Date?
  let logicalDay: String
  enum Field: Equatable {
    case plan(hasTime: Bool)
    case deadline
    case suggestion
  }
  let field: Field
  private var isDeadline: Bool { field == .deadline }
  private var hasTime: Bool { field == .plan(hasTime: true) }
  private var identifier: String { isDeadline ? "mobileCapture.due" : "mobileCapture.day" }
  private var hint: String { isDeadline ? MobileTaskFieldCopy.dueHint : MobileTaskFieldCopy.doOnHint }
  @State private var editing = false
  @Environment(\.calendar) private var calendar

  private var today: Date? { PlannedDayBridge.storageDate(forLogicalDay: logicalDay) }
  private var day: Date? { selection ?? (hasTime ? today : nil) }
  private var label: String { MobileTaskFieldCopy.title(isDeadline ? .due : .doOn) }
  private var value: String {
    day.map { LorvexDayPhrase.phrase(for: $0, logicalDay: logicalDay, position: .leading) }
      ?? MobileTaskFieldCopy.noDate
  }

  var body: some View {
    Button {
      editing = true
    } label: {
      if field == .suggestion {
        LabeledContent {
          HStack(spacing: LorvexDesign.Spacing.s) {
            Text(value)
            Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
          }
        } label: {
          Label(label, systemImage: "calendar")
        }
        .contentShape(Rectangle())
      } else {
        MobileCaptureOption(
          header: label, title: value, fallback: isDeadline ? "flag" : "calendar",
          tint: day == nil ? .secondary : isDeadline ? LorvexDesign.Palette.dueSoon : LorvexDesign.Palette.accent,
          isEmpty: day == nil)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
    .accessibilityValue(value)
    .accessibilityHint(hint)
    .accessibilityIdentifier(field == .suggestion ? "suggestions.day" : identifier)
    .popover(isPresented: $editing) {
      ScrollView {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
          HStack {
            Text(label).font(.headline)
            Spacer()
            Button(MobileTaskFieldCopy.done) { editing = false }
          }
          LorvexFlowLayout(
            spacing: LorvexDesign.Spacing.s,
            lineSpacing: LorvexDesign.Spacing.s, fillsWidth: true
          ) {
            quickDay(MobileCaptureCopy.today, offset: 0)
            quickDay(MobileCaptureCopy.tomorrow, offset: 1)
            if selection != nil && !hasTime {
              MobileFieldChip(title: MobileTaskFieldCopy.noDate, isSelected: false) { choose(nil) }
                .accessibilityIdentifier(identifier + ".clear")
            }
          }
          #if os(iOS)
            MobileOptionalDayGrid(
              title: label,
              selection: day.map { PlannedDayBridge.displayDate(forStorageDate: $0, timeZone: calendar.timeZone) },
              calendar: calendar
            ) { picked in
              choose(picked.map { PlannedDayBridge.storageDate(forLocalInstant: $0, timeZone: calendar.timeZone) })
            }
            .frame(maxWidth: 380)
            .frame(maxWidth: .infinity)
          #endif
          Text(hint)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding()
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(idealWidth: 380, idealHeight: 520)
      #if os(iOS)
        .presentationCompactAdaptation(.sheet)
        .mobileCompactEditorSheetPresentation(cardHeight: 520)
      #endif
    }
  }

  @ViewBuilder private func quickDay(_ title: String, offset: Int) -> some View {
    if let date = PlannedDayBridge.storageDate(forLogicalDay: logicalDay, addingDays: offset) {
      MobileFieldChip(title: title, isSelected: day == date) { choose(date) }
        .accessibilityIdentifier(identifier + ".\(offset)")
    }
  }

  private func choose(_ date: Date?) {
    guard date != nil || !hasTime else { return }
    selection = date
    editing = false
  }
}
