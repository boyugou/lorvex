import LorvexCore
import LorvexWidgetKitSupport
import SwiftUI
import WidgetKit

/// One of the day's calendar events under the Today widget's tasks, as
/// the app's schedule draws an event: a thin bar in the event's color where a
/// task has its circle, since an event is not the person's to complete, then
/// its title, and its time at the trailing edge in the column a task's time
/// takes ("2:00 PM", "Until 3:00 PM" in the accent while it runs, "All day").
/// The row opens the calendar on the day shown in the widget.
///
/// The bar stands in a column as wide as a task's circle and centered on it,
/// on the lead ring's axis under a lead task, so the titles start where the
/// tasks' titles do. A row is shorter than a task's, which is as tall as its
/// complete button; an event has no button.
struct WidgetEventRowView: View {
  let row: WidgetEventRenderRow
  var leadRingDiameter: CGFloat?
  @ScaledMetric(relativeTo: WidgetType.rowTextStyle) private var circleColumn = widgetRowHeight
  @ScaledMetric(relativeTo: WidgetType.rowTextStyle) private var height: CGFloat = 24

  var body: some View {
    HStack(spacing: leadRingDiameter == nil ? 0 : LorvexDesign.Spacing.s) {
      bar
        .frame(
          width: leadRingDiameter ?? circleColumn,
          alignment: leadRingDiameter == nil ? .leading : .center)
      Link(destination: row.calendarURL) { label }
    }
    .frame(height: height)
  }

  /// A circle glyph's footprint, hidden, with the bar at its center, so the
  /// bar sits where a task row's circle does at every text size.
  private var bar: some View {
    Image(systemName: "circle")
      .font(WidgetType.row)
      .imageScale(.large)
      .hidden()
      .overlay {
        Capsule()
          .fill(LorvexDesign.Palette.eventTint(row.color))
          .frame(width: 3)
          .padding(.vertical, LorvexDesign.Spacing.xxs)
          .widgetAccentable()
      }
      .accessibilityHidden(true)
  }

  private var label: some View {
    // Absolute colors: the enclosing `Link` sets the foreground to the
    // accent, as on a task row.
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Text(userContent: row.title)
        .font(WidgetType.row)
        .foregroundStyle(Color.primary)
        .lineLimit(1)
        .privacySensitive()
      Spacer(minLength: 0)
      Text(row.timeLabel)
        .font(WidgetType.meta)
        .foregroundStyle(row.tone == .running ? LorvexDesign.Palette.accent : Color.secondary)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(row.title), \(row.timeLabel)")
  }
}

/// After the last task, keep one event legible on a small tile or at a
/// text size where the medium tile cannot hold both a heading and rows.
struct WidgetEventFocus: View {
  let event: WidgetEventRenderRow
  let model: WidgetRenderModel
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Link(destination: event.calendarURL) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          time.layoutPriority(1)
          Text(userContent: event.title)
            .font(typeSize.isAccessibilitySize ? WidgetType.label : WidgetType.title)
            .foregroundStyle(Color.primary)
            .multilineTextAlignment(.leading)
            .lineLimit(3)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.7 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.title), \(event.timeLabel)")
        .privacySensitive()
      }
      Spacer(minLength: 0)
      if let stale = model.staleAgeLabel {
        WidgetStaleAgeLabel(stale)
      } else if !typeSize.isAccessibilitySize {
        WidgetFootLine(model: model, showsDone: true)
      }
    }
  }

  private var time: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      if !typeSize.isAccessibilitySize {
        Image(systemName: "calendar")
          .font(WidgetType.title)
          .foregroundStyle(LorvexDesign.Palette.eventTint(event.color))
          .widgetAccentable()
      }
      ViewThatFits(in: .horizontal) {
        Text(event.timeLabel).font(WidgetType.display).fixedSize()
        Text(event.timeLabel).font(WidgetType.title).fixedSize()
        WidgetSpaceWrappedText(event.timeLabel)
          .font(WidgetType.label)
          .dynamicTypeSize(...DynamicTypeSize.accessibility1)
          .minimumScaleFactor(0.8)
      }
      .monospacedDigit()
      .multilineTextAlignment(.leading)
      .foregroundStyle(event.tone == .running ? LorvexDesign.Palette.accent : Color.primary)
    }
  }
}
