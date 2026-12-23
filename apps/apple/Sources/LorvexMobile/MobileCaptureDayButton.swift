import LorvexCore
import SwiftUI

/// One detail of the task being captured, between its title and its notes. The
/// list and the day open an editor and end in a chevron; a detail read out of
/// the sentence is changed there and has none.
struct MobileCaptureOption: View {
  let title: String
  let symbol: String?
  let tint: Color
  var opensEditor = true

  init(title: String, icon: String? = nil, fallback: String, tint: Color) {
    self.title = title
    self.symbol = LorvexSymbol.name(for: icon, fallback: fallback)
    self.tint = tint
  }

  init(_ word: LorvexCapturePreview.Word) {
    title = word.label
    symbol = word.systemImage
    tint = word.tint
    opensEditor = false
  }

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      if let symbol {
        Image(systemName: symbol)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(tint)
          .accessibilityHidden(true)
      }
      Text(userContent: title)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
      if opensEditor {
        Image(systemName: "chevron.down")
          .font(.caption.weight(.semibold))
          .foregroundStyle(Color.primary.opacity(0.72))
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: LorvexDesign.Spacing.l, style: .continuous))
    .frame(minHeight: 44)
    .contentShape(Rectangle())
  }
}

struct MobileCaptureDayButton: View {
  /// The persisted day is expressed at UTC midnight. Only the month grid
  /// uses the local time zone.
  @Binding var selection: Date?
  let logicalDay: String
  let hasTime: Bool
  let replacesDay: Bool
  var formRow = false
  @State private var editing = false
  @Environment(\.calendar) private var calendar

  private var today: Date? { PlannedDayBridge.storageDate(forLogicalDay: logicalDay) }
  private var day: Date? { selection ?? (hasTime ? today : nil) }
  private var label: String { MobileTaskFieldCopy.title(.doOn) }
  private var value: String {
    day.map { LorvexDayPhrase.phrase(for: $0, logicalDay: logicalDay, position: .leading) }
      ?? MobileTaskFieldCopy.noDate
  }

  var body: some View {
    Button {
      editing = true
    } label: {
      if formRow {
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
          title: day == nil && !replacesDay ? label : value, fallback: "calendar",
          tint: day == nil ? .secondary : LorvexDesign.Palette.accent)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
    .accessibilityValue(value)
    .accessibilityHint(MobileTaskFieldCopy.doOnHint)
    .accessibilityIdentifier(formRow ? "suggestions.day" : "mobileCapture.day")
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
                .accessibilityIdentifier("mobileCapture.day.clear")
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
          Text(MobileTaskFieldCopy.doOnHint)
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
        .accessibilityIdentifier("mobileCapture.day.\(offset)")
    }
  }

  private func choose(_ date: Date?) {
    guard date != nil || !hasTime else { return }
    selection = date
    editing = false
  }
}
