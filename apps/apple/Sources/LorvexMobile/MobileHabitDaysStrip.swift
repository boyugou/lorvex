import LorvexCore
import SwiftUI

/// Selecting a day changes the controls below it. A tap here never writes
/// history. The date stays visible even when the day has already been kept.
struct MobileHabitDaysStrip: View {
  nonisolated static let minimumDayWidth: CGFloat = 44
  let days: [MobileHabitDay]
  let selected: MobileHabitDay
  let select: (MobileHabitDay) -> Void

  /// Keep every date reachable even where seven 44-point columns won't fit.
  /// A menu also gives large text a full line for each day and its reading.
  var dateMenu: some View {
    Menu {
      ForEach(days.reversed()) { day in
        Button {
          select(day)
        } label: {
          let title = "\(day.spokenDate) · \(day.reading)"
          if day.id == selected.id {
            Label(title, systemImage: "checkmark")
          } else {
            Text(title)
          }
        }
        .accessibilityIdentifier("mobileHabits.day.\(day.id)")
      }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "calendar")
        Text(selected.heading)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier("mobileHabits.detail.chooseDate")
  }

  var body: some View {
    HStack(spacing: 0) {
      ForEach(days) { day in
        let active = day.id == selected.id
        Button {
          select(day)
        } label: {
          VStack(spacing: LorvexDesign.Spacing.xs) {
            Text(LorvexDateFormatters.string(day.date, template: "EEEEE", timeZone: .gmt))
              .font(.caption.weight(.medium))
              .foregroundStyle(Color.primary.opacity(0.72))
            Text(LorvexDateFormatters.dayNumber(day.date, timeZone: .gmt))
              .font(.body.weight(active || day.isToday ? .bold : .regular).monospacedDigit())
              .foregroundStyle(active ? LorvexDesign.Palette.card : Color.primary)
              .frame(minWidth: 32, minHeight: 32)
              .background(active ? Color.primary : .clear, in: Circle())
            mark(day)
              .font(.caption.weight(.bold))
              .frame(minHeight: 16)
          }
          .fixedSize()
          .padding(.horizontal, LorvexDesign.Spacing.xs)
          .padding(.vertical, LorvexDesign.Spacing.s)
          .frame(minWidth: Self.minimumDayWidth, maxWidth: .infinity, minHeight: 44)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.spokenDate)
        .accessibilityValue(day.reading)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("mobileHabits.day.\(day.id)")
      }
    }
  }

  @ViewBuilder
  private func mark(_ day: MobileHabitDay) -> some View {
    if day.skipped {
      Image(systemName: LorvexHabitSkip.glyph)
        .foregroundStyle(Color.primary.opacity(0.68))
    } else if day.isMet {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(LorvexDesign.Palette.doneFill)
    } else if day.count > 0 {
      ViewThatFits(in: .horizontal) {
        if day.id != selected.id {
          Text(verbatim: "\(day.count.formatted())/\(day.target.formatted())")
            .monospacedDigit().fixedSize()
        }
        MobileProgressRing(value: Double(day.count) / Double(day.target), size: 12, lineWidth: 2)
      }
      .frame(width: 32)
    } else {
      Capsule().fill(Color.primary.opacity(0.4)).frame(width: 9, height: 2)
    }
  }
}

extension MobileHabitDay {
  var heading: String {
    isToday
      ? MobileHabitCheckInCopy.periodTitle(.day)
      : LorvexDateFormatters.string(date, template: "EEEMMMd", timeZone: .gmt)
  }

  var spokenDate: String {
    LorvexDateFormatters.string(date, dateStyle: .full, timeZone: .gmt)
  }

  var reading: String {
    if skipped {
      return String(
        localized: "habits.detail.heatmap.legend.skipped", defaultValue: "Skipped",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
    return "\(count.formatted()) / \(target.formatted())"
  }
}
