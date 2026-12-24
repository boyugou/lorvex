import SwiftUI
#if os(macOS)
  import AppKit
#elseif os(iOS)
  import UIKit
#endif

/// Shared design tokens for every Lorvex Apple surface (macOS, iOS, iPadOS,
/// watchOS).
///
/// Typography, spacing, and radius tokens; the color and surface tokens live in
/// `LorvexDesignSystem.swift` (`LorvexDesign.Palette`). The contract every
/// surface composes from is documented in `docs/design/DESIGN_SYSTEM.md`.
public enum LorvexDesign {
  /// Semantic typography scale, tuned per platform.
  ///
  /// Both platforms use the system's native reading sizes: on iOS/iPadOS
  /// row titles are `.body` (17pt) and metadata `.subheadline` /
  /// `.footnote`, the sizes Apple's own list-based apps use, so rows read at the
  /// density of the platform rather than one notch larger. On macOS the primary
  /// row tokens hold a fixed 14pt: a system font can carry a custom point size
  /// or track Dynamic Type, not both, and 14pt is the deliberate reading size
  /// for content rows on a pointer-driven surface (see `primaryText`). Every
  /// other token is built on a Dynamic Type text style and scales with the
  /// user's accessibility settings.
  public enum Typography {
    #if os(macOS)
      /// Screen / pane title (e.g. the task title field).
      public static let screenTitle = Font.system(.title, design: .default).weight(.semibold)
      /// The name a detail pane leads with: an inspector's task or habit title,
      /// a memory's title. One step below a screen title, so a sentence-long
      /// title wraps to a few lines in the inspector's narrow column. A fixed
      /// 17pt (the `.title2` size) rather than the `.title2` text style: that
      /// style's line metrics leave a wrapped `TextField` a hundredth of a point
      /// shorter than its last line needs, and AppKit then does not draw the
      /// line (`TitleFieldFitTests`).
      public static let detailTitle = Font.system(size: 17, weight: .semibold)
      /// Section / disclosure-group header.
      public static let sectionHeader = Font.system(.title3, design: .default).weight(.semibold)
      /// Primary row text — the main content of a row (task names, notes labels).
      /// Fixed 14pt rather than `.body` (13pt): content rows are the surface the
      /// user reads all day, and at 13pt they sit undersized against the window's
      /// whitespace (peer task managers set list titles at ~14). This token does
      /// not track Dynamic Type — a system font keeps either a custom point size
      /// or text-style scaling, not both, and the 14pt size wins here. The
      /// scaling metadata styles below cover the smaller content text.
      public static let primaryText = Font.system(size: 14)
      /// Emphasized primary text where a row needs a touch more weight. Fixed-size
      /// for the same reason as `primaryText`.
      public static let primaryEmphasis = Font.system(size: 14, weight: .medium)
      /// Secondary / metadata text — labels, captions, status lines. Built on the
      /// `.callout` text style (macOS's native 12pt) so it tracks Dynamic Type.
      public static let secondaryText = Font.system(.callout, design: .default)
      /// Tertiary text — dense, low-emphasis metadata in compact content rows
      /// (due dates, durations, tags). Built on the `.subheadline` text style
      /// (macOS's native 11pt) so it tracks Dynamic Type; `.caption` (10pt) is
      /// below comfortable reading size for metadata that still carries meaning.
      public static let tertiaryText = Font.system(.subheadline, design: .default)
    #else
      /// Screen title where a view draws its own (system navigation titles are
      /// preferred).
      public static let screenTitle = Font.system(.largeTitle, design: .default).weight(.bold)
      /// The name a detail screen leads with (a task's, habit's, or memory's
      /// title): one step above a row title so the screen reads as being about
      /// that item, below a screen title so it does not compete with navigation.
      public static let detailTitle = Font.system(.title2, design: .default).weight(.semibold)
      /// Card or section title.
      public static let sectionHeader = Font.system(.headline, design: .default)
      /// Primary row text — the main content of a row (task names, notes, editors).
      public static let primaryText = Font.system(.body, design: .default)
      /// Emphasized primary text where a row needs a touch more weight.
      public static let primaryEmphasis = Font.system(.body, design: .default).weight(.semibold)
      /// Secondary / metadata text — labels, captions, status lines.
      public static let secondaryText = Font.system(.subheadline, design: .default)
      /// Tertiary text — dense, low-emphasis metadata in compact content rows
      /// (timestamps, counts, chips).
      public static let tertiaryText = Font.system(.footnote, design: .default)
    #endif
  }

  /// Spacing scale for consistent, generous padding and inter-element gaps.
  public enum Spacing {
    /// A one-point optical inset or gap where two marks must almost touch.
    public static let hairline: CGFloat = 1
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 6
    public static let s: CGFloat = 8
    public static let m: CGFloat = 14
    public static let l: CGFloat = 22
    public static let xl: CGFloat = 32
  }

  /// The timing every animation takes, so a change of the same kind moves at
  /// the same speed on every surface. Pass a token to the Reduce Motion
  /// helpers (`lorvexAnimated`, `reduceMotionAnimation`, `lorvexAnimation`),
  /// which apply no animation while Reduce Motion is on.
  public enum Motion {
    /// A control answering a tap in place: a selection, a toggle, a chip or
    /// badge appearing, a color or icon chosen, a short list reordering.
    public static let quick = Animation.snappy(duration: 0.18)
    /// Content changing shape: a section expanding or collapsing, a composer
    /// or field unfolding, rows added to or removed from a list, a pane or a
    /// toast appearing. The Reduce Motion helpers' default.
    public static let standard = Animation.snappy(duration: 0.25)
    /// Moving between whole pages of content: the calendar's day, week, and
    /// month, the setup steps.
    public static let page = Animation.snappy(duration: 0.35)
    /// Opacity alone: a hover highlight, a pressed tile, actions revealed on
    /// hover.
    public static let fade = Animation.easeOut(duration: 0.14)
    /// A ring, bar, or arc filling to a new value.
    public static let progress = Animation.easeInOut(duration: 0.3)
    /// The acknowledgment of a completion: a check or ring scaling up.
    public static let pop = Animation.spring(response: 0.34, dampingFraction: 0.55)
    /// The return from a `pop`.
    public static let settle = Animation.spring(response: 0.3, dampingFraction: 0.7)
    /// A milestone badge arriving.
    public static let celebrate = Animation.spring(response: 0.45, dampingFraction: 0.6)
    /// A loading placeholder's sweep, repeating until the content arrives.
    public static let shimmer = Animation.linear(duration: 1.4).repeatForever(autoreverses: false)
  }

  /// Corner radius scale for grouped containers.
  public enum Radius {
    public static let s: CGFloat = 6
    public static let m: CGFloat = 10
  }

  /// Widths of columns that hold text, at the default text size. A view scales
  /// them with the text through `@ScaledMetric`, relative to the style the
  /// column holds on iPhone and iPad, so the text keeps fitting as it grows.
  public enum TextColumn {
    /// Holds the widest clock time ("10:40 AM") in `Typography.secondaryText`
    /// with monospaced digits, with points to spare at every size down to the
    /// smallest: 60 for the callout style on macOS, 72 for the subheadline
    /// style on iOS and iPadOS. The timeline rows, the now marker, and the
    /// assistant's change rows set their times in this column.
    #if os(macOS)
      public static let clockTime: CGFloat = 60
    #else
      public static let clockTime: CGFloat = 72
    #endif

    /// The clock column's width at the default text size for the display
    /// locale: the widest hour's time ("10:40 AM", "上午 11:40", "오전 11:40")
    /// on one line in the secondary text font with monospaced digits, plus a
    /// little room, and never narrower than ``clockTime``. Callers scale it
    /// with the text style, as the times scale.
    @MainActor public static func clockTimeWidth() -> CGFloat {
      let labels = (0..<24).map { lorvexClockTimeLabel(minutes: $0 * 60 + 40) }
      let key = labels.joined(separator: "\u{1F}")
      if let cached = clockTimeWidths[key] { return cached }
      #if os(macOS)
        let size = NSFont.preferredFont(forTextStyle: .callout).pointSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
      #elseif os(iOS)
        let size = UIFont.preferredFont(
          forTextStyle: .subheadline, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)
        ).pointSize
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
      #endif
      #if os(macOS) || os(iOS)
        let widest = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let width = max(clockTime, (widest + 4).rounded(.up))
      #else
        let width = clockTime
      #endif
      clockTimeWidths[key] = width
      return width
    }

    @MainActor private static var clockTimeWidths: [String: CGFloat] = [:]

    /// Holds the widest review day ("Wed, May 20", "10月30日 周五") in
    /// `Typography.secondaryText` semibold at every size from the smallest up
    /// to xLarge: 84 for the callout style on macOS, 104 for the subheadline
    /// style on iOS and iPadOS. The week review's day rows set their day in
    /// this column, so every day's note starts at one edge.
    #if os(macOS)
      public static let reviewDay: CGFloat = 84
    #else
      public static let reviewDay: CGFloat = 104
    #endif

    /// The widest Today and Review grow on iPad, so moving between them keeps
    /// one column and a line stays easy to read.
    public static let page: CGFloat = 680
  }

  /// Layout metrics for the calendar timeline grid, kept in the design system so
  /// the grid's vertical scale is a named token like the spacing and radius
  /// scales rather than a bare literal in the grid views.
  public enum CalendarMetrics {
    /// Height of one hour row in the week / day timeline grid. Every timeline
    /// geometry calculation — event-block placement, the now-line offset, and
    /// the drag-to-create / resize math — reads from this one value, so the
    /// whole grid scales together. 48pt yields a 24pt half-hour slot: a
    /// comfortable pointer drag target without making a full day scroll too far.
    public static let hourHeight: CGFloat = 48

    /// Height below which a compact block (``compactLaneWidth``) drops the
    /// vertical padding around its title, so the line it can hold stays
    /// inside it. A block only gets this short when another block starts
    /// right after it: otherwise `CalendarGridModel.minBlockMinutes` holds it
    /// open to 20 minutes, which is at least 16pt on every grid. A full-width
    /// block arranges its text by measurement instead
    /// (`LorvexCalendarBlockText`).
    public static let tightBlockHeight: CGFloat = 16

    /// Lane width below which a timed block goes compact: its title alone
    /// (`LorvexCalendarCompactBlockTitle`), with up to five lines that fit
    /// the block, with no time line and no completion ring. A seven-day week on a
    /// phone gives each day about 44pt, and a Mac week of three overlapping
    /// blocks in a 1440pt window about 54pt a lane, where a title beside a
    /// ring or over a time keeps only a letter or two.
    public static let compactLaneWidth: CGFloat = 64

    /// The weight of a timed block's title. The Mac's blocks are smaller and
    /// denser than the phone's, so their titles take a heavier weight to stay
    /// legible.
    public static var blockTitleWeight: Font.Weight {
      #if os(macOS)
        .semibold
      #else
        .medium
      #endif
    }

    /// Height of the all-day strip, at the default text size on a phone, beyond
    /// which it scrolls within itself: about four and a half rows of pills, the
    /// half row showing that more follow. The strip sits above the hours, so a
    /// day with a dozen unscheduled tasks would otherwise push the hours off the
    /// screen. A narrow week with stacked multi-day events can use two more
    /// lines. A wide layout allows twice the base height.
    public static let allDayStripMaxHeight: CGFloat = 124

    /// The title face of a compact block (``compactLaneWidth``) and of the
    /// all-day pills in columns that narrow: SF's condensed width, so a
    /// typical word ("Refactor", "Customer") fits a phone week's column whole
    /// instead of breaking inside the word.
    public static let compactBlockText = Font.system(.caption2, design: .default)
      .weight(.medium).width(.condensed)

    /// Gap between the rightmost event lane and the trailing edge of its day
    /// column. Without it a block ends two points from the edge, which on a
    /// wide single-day column (iPad regular width) reads as an event running
    /// off the screen rather than sitting inside the day. Lane placement
    /// divides the column width minus this inset; the column's own width is
    /// unchanged, so the drag-across-days step still measures a whole day.
    public static let laneTrailingInset: CGFloat = 8

    /// The trailing gap for a day column `columnWidth` wide: the full
    /// ``laneTrailingInset`` on a wide column, shrinking with the column to 2pt
    /// on a phone week's, where 8pt would take a fifth of the block's width
    /// from its title and the column's own gridline already parts it from the
    /// next day.
    public static func laneTrailingInset(columnWidth: CGFloat) -> CGFloat {
      min(laneTrailingInset, max(2, columnWidth * 0.04))
    }
  }
}
