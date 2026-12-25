import SwiftUI

/// The title and time inside a timed block on a calendar grid, arranged by the
/// room the block actually has rather than by fixed height thresholds, so a
/// script with taller lines (Devanagari, Thai, Arabic), a larger text size, or
/// a narrow lane still fits. The first arrangement that fits the block is
/// drawn:
///
/// 1. up to five title lines, keeping the time and any handoff below them;
/// 2. the title on one line, with the time under it;
/// 3. one line: the title with the time beside it when both fit whole,
///    otherwise the title alone;
/// 4. the title alone, centered and scaled down as far as ``minimumScale``,
///    so a block shorter than one line of text still shows the title whole
///    instead of clipping its lower half.
///
/// The first two arrangements keep `verticalPadding` above and below the
/// text; the last two give the block every point it has, at the cost of the
/// breathing room. A time shows the range ("1:00 – 1:30 PM") where it fits
/// the width, otherwise the single time ("1:00 PM"), and where that does not
/// fit either the time line is left empty rather than cut short. An
/// arrangement that leaves the time out relies on the block's accessibility
/// label, which the caller sets, to name it.
///
/// `accessory` leads every arrangement, aligned to the title's first baseline
/// (a task block's completion circle); an event block passes none. A done
/// block (a plan block whose task is completed) reads struck through and
/// secondary.
public struct LorvexCalendarBlockText<Accessory: View>: View {
  /// The smallest scale the last arrangement draws the title at. A block
  /// still shorter than the title's line at this size clips it evenly at the
  /// top and bottom, which keeps the middle of the glyphs readable.
  public static var minimumScale: CGFloat { 0.8 }

  private let title: String
  private let time: String?
  private let range: String?
  private let location: String?
  private let titleFont: Font
  private let isDone: Bool
  private let handoff: ScheduleHandoff?
  private let verticalPadding: CGFloat
  private let accessorySpacing: CGFloat
  private let accessory: Accessory

  /// - Parameters:
  ///   - title: The event's or task's title.
  ///   - time: The block's time: its start ("1:00 PM"), or the end of an event
  ///     that started on an earlier day ("Until 1:00 AM"); nil for a block
  ///     that shows no time.
  ///   - range: The time range ("1:00 – 1:30 PM"), drawn instead of `time`
  ///     where it fits the width; nil to always draw `time`.
  ///   - location: A place to show only when the whole clock and place fit.
  ///   - titleFont: The reading size available for the lane.
  ///   - isDone: Strikes the title through and draws it secondary.
  ///   - verticalPadding: The space above and below the text in every
  ///     arrangement but the last.
  ///   - accessorySpacing: The gap between `accessory` and the text.
  ///   - accessory: The view leading the text, aligned to its first baseline.
  public init(
    title: String,
    time: String?,
    range: String? = nil,
    isDone: Bool = false,
    handoff: ScheduleHandoff? = nil,
    location: String? = nil,
    titleFont: Font = LorvexDesign.Typography.tertiaryText,
    verticalPadding: CGFloat = 2,
    accessorySpacing: CGFloat = 3,
    @ViewBuilder accessory: () -> Accessory
  ) {
    self.title = title
    self.time = time
    self.range = range
    let place = location?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.location = place.flatMap { $0.isEmpty || $0.contains(where: \.isNewline) ? nil : $0 }
    self.titleFont = titleFont
    self.isDone = isDone
    self.handoff = handoff
    self.verticalPadding = verticalPadding
    self.accessorySpacing = accessorySpacing
    self.accessory = accessory()
  }

  public var body: some View {
    ViewThatFits(in: .vertical) {
      if let time {
        if let handoff {
          padded(withHandoff(handoff, time: time, lines: 5))
          padded(withHandoff(handoff, time: time, lines: 2))
        }
        padded(stacked(titleLines: 5, time: time))
        padded(stacked(titleLines: 3, time: time))
        padded(stacked(titleLines: 2, time: time))
        padded(stacked(titleLines: 1, time: time))
      } else {
        padded(titleText.lineLimit(5))
        padded(titleText.lineLimit(3))
        padded(titleText.lineLimit(2))
      }
      centered(oneLine)
      centered(titleText.lineLimit(1).minimumScaleFactor(Self.minimumScale))
    }
  }

  /// The accessory beside `text`, padded above and below.
  private func padded(_ text: some View) -> some View {
    beside(text).padding(.vertical, verticalPadding)
  }

  /// The accessory beside `text`, centered in the block's full height. The
  /// zero minimum lets a line taller than the block overflow it evenly at the
  /// top and bottom instead of making the block's content taller than the
  /// block.
  private func centered(_ text: some View) -> some View {
    beside(text).frame(minHeight: 0, maxHeight: .infinity)
  }

  private func beside(_ text: some View) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: accessorySpacing) {
      accessory
      text
    }
  }

  /// The title with the time beside it when both fit whole (the range, else
  /// the single time), otherwise the title alone.
  private var oneLine: some View {
    ViewThatFits(in: .horizontal) {
      if let time {
        if let location {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
            titleText.lineLimit(1)
            clockAndPlace(range ?? time, location)
          }
          .fixedSize()
        }
        if let range { titleBeside(range) }
        titleBeside(time)
      }
      titleText.lineLimit(1)
    }
  }

  private func titleBeside(_ label: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
      titleText.lineLimit(1)
      timeText(label)
    }
  }

  private func withHandoff(_ marker: ScheduleHandoff, time: String, lines: Int) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      stacked(titleLines: lines, time: time)
      marker.calendarCaption
    }
  }

  /// The title over its time line.
  private func stacked(titleLines: Int, time: String) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.hairline) {
      titleText.lineLimit(titleLines)
      ViewThatFits(in: .horizontal) {
        if let location { clockAndPlace(range ?? time, location) }
        if let range { timeText(range) }
        timeText(time)
        // A lane narrower than the single time: "11:00 A" tells less than no
        // time does.
        Color.clear.frame(width: 0, height: 0)
      }
    }
  }

  /// Leave the place out entirely when showing it would shorten a title or clock.
  private func clockAndPlace(_ clock: String, _ location: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
      timeText(clock)
      Image(systemName: "mappin").accessibilityHidden(true)
      Text(userContent: location).lineLimit(1)
    }
    .font(LorvexDesign.Typography.tertiaryText)
    .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    .fixedSize()
  }

  private var titleText: some View {
    Text(userContent: title)
      .font(titleFont.weight(LorvexDesign.CalendarMetrics.blockTitleWeight))
      .foregroundStyle(isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      .strikethrough(isDone)
  }

  /// Whole on one line, so a `ViewThatFits` can tell whether it fits.
  private func timeText(_ label: String) -> some View {
    Text(label)
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      .monospacedDigit()
      .lineLimit(1)
      .fixedSize()
  }
}

extension LorvexCalendarBlockText where Accessory == EmptyView {
  /// A block with no leading accessory, such as a calendar event's.
  public init(
    title: String,
    time: String?,
    range: String? = nil,
    isDone: Bool = false,
    verticalPadding: CGFloat = 2
  ) {
    self.init(
      title: title, time: time, range: range, isDone: isDone, verticalPadding: verticalPadding
    ) { EmptyView() }
  }
}

extension View {
  /// Keep the label inside the visible part of a long appointment. Apply this
  /// before the fixed block frame so only the label and its accessory move.
  /// The time axis, hit area, resize grips and drag coordinates stay put.
  /// On the phone the scroll coordinate space starts after its content
  /// margin. That margin is visible too, including a :45 start above the
  /// hour the grid first scrolled to.
  public func lorvexCalendarScrollingLabel(blockHeight: CGFloat, topMargin: CGFloat = 0) -> some View {
    visualEffect { content, proxy in
      let top = proxy.frame(in: .scrollView(axis: .vertical)).minY
      let room = max(0, blockHeight - proxy.size.height)
      return content.offset(y: min(room, max(0, -top - topMargin)))
    }
  }
}
