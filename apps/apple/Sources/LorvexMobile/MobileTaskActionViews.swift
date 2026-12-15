import LorvexCore
import SwiftUI
#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// The secondary actions under a task's title, as one row of equal tiles in
/// the style of a contact card's actions: an icon over a short name. The
/// status transition itself (Complete / Reopen / Move to Open) is the
/// detail's prominent action (in the toolbar of a screen, in the header row of
/// a split's pane), so the tiles offer Start or Pause, Defer and Someday. A parked (someday) task's toolbar action is
/// Move to Open, so it gets a Complete tile to finish in one tap. Only actions
/// the task's status allows are shown, and a task that allows none (completed
/// or cancelled) shows no tiles. At accessibility text sizes each action gets
/// its own row. The tiles' names share one size, fitted to the row by
/// ``MobileTaskActionLabelFit``, and when any name wraps onto a second line
/// every tile keeps room for one, so the symbols stay on one line across the
/// row.
///
/// While a task the task waits on is unfinished (`isHeldUp`), Start stays in
/// its place but is unavailable, and the section's footer says why: the core
/// would refuse the start, so the tile does not offer it.
struct MobileTaskActionSection: View {
  let task: LorvexTask
  let isMutating: Bool
  /// While the read is pending, disable Start without announcing a blocker.
  let isHeldUp: Bool?
  let actions: MobileTaskRowActions
  let markSomeday: () async -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// The row's width, measured, which the tiles' names are fitted to.
  @State private var rowWidth: CGFloat = 0
  /// The tiles' name size at the default text size (the footnote style's),
  /// scaled with the text.
  @ScaledMetric(relativeTo: .footnote) private var labelBaseSize: CGFloat = 13

  enum Tile: Hashable {
    case start, pause, complete, deferTask, someday
  }

  /// The tiles `status` allows, in order.
  static func tiles(for status: LorvexTask.Status) -> [Tile] {
    switch status {
    case .open: [.start, .deferTask, .someday]
    case .inProgress: [.pause, .deferTask]
    case .someday: [.complete, .deferTask]
    case .completed, .cancelled: []
    }
  }

  var body: some View {
    let tiles = Self.tiles(for: task.status)
    if !tiles.isEmpty {
      let columns = dynamicTypeSize.isAccessibilitySize ? 1 : tiles.count
      let titles = tiles.map(title(for:))
      let textWidth = MobileTaskActionLabelFit.textWidth(rowWidth: rowWidth, columns: columns)
      let size =
        labelBaseSize
        * MobileTaskActionLabelFit.scale(titles: titles, size: labelBaseSize, width: textWidth)
      let label = MobileTaskActionLabelStyle(
        size: size,
        reservesSecondLine: MobileTaskActionLabelFit.wraps(
          titles: titles, size: size, width: textWidth))
      Section {
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: LorvexDesign.Spacing.s), count: columns),
          spacing: LorvexDesign.Spacing.s
        ) {
          ForEach(tiles, id: \.self) { tile in
            view(for: tile, label: label)
          }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        .disabled(isMutating)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
      } footer: {
        if isStartHeldUp(tiles) {
          Text(Self.heldUpReason)
            .foregroundStyle(Color.primary.opacity(0.72))
            .accessibilityIdentifier("task.detail.start.heldUpReason")
        }
      }
    }
  }

  /// Why Start is unavailable, in the wording the app shows when the core
  /// refuses such a start.
  private static var heldUpReason: String {
    UserFacingError.Reason.taskStartBlocked.localizedMessage
  }

  private func isStartHeldUp(_ tiles: [Tile]) -> Bool {
    isHeldUp == true && tiles.contains(.start)
  }

  /// The name `tile` shows.
  private func title(for tile: Tile) -> String {
    switch tile {
    case .start: MobileTaskActionCopy.start
    case .pause: MobileTaskActionCopy.pause
    case .complete: MobileTaskActionCopy.complete
    case .deferTask: MobileTaskActionCopy.deferTask
    case .someday:
      String(
        localized: "task_detail.tile.someday", defaultValue: "Someday", table: "Localizable",
        bundle: MobileL10n.bundle)

    }
  }

  @ViewBuilder
  private func view(for tile: Tile, label: MobileTaskActionLabelStyle) -> some View {
    switch tile {
    case .start:
      button(tile, "play.fill", id: "task.detail.start", label: label) {
        await actions.start()
      }
      .disabled(isHeldUp != false)
      .accessibilityHint(isHeldUp == true ? Self.heldUpReason : "")
    case .pause:
      button(tile, "pause.fill", id: "task.detail.pause", label: label) {
        await actions.pause()
      }
    case .complete:
      button(tile, "checkmark", id: "task.detail.completeParked", label: label) {
        await actions.complete()
      }
    case .deferTask:
      MobileDeferMenu(deferByDays: actions.deferByDays) {
        MobileTaskActionTile(
          title: title(for: tile), systemImage: "clock.arrow.circlepath", label: label)
      }
      .menuStyle(.button)
      .buttonStyle(LorvexTileButtonStyle())
      .accessibilityIdentifier("task.detail.defer")
    case .someday:
      button(tile, "moon", id: "task.detail.moveToSomeday", label: label) {
        await markSomeday()
      }
    }
  }

  private func button(
    _ tile: Tile, _ systemImage: String, id: String, label: MobileTaskActionLabelStyle,
    action: @escaping () async -> Void
  ) -> some View {
    Button {
      Task { await action() }
    } label: {
      MobileTaskActionTile(
        title: title(for: tile), systemImage: systemImage, label: label)
    }
    .buttonStyle(LorvexTileButtonStyle())
    .accessibilityIdentifier(id)
  }
}

/// Keep both handoff choices with the assistant's context. A long translation
/// or large text gives each its own line and the full width of the row.
struct MobileTaskDelegationActions: View {
  let task: LorvexTask
  let isMutating: Bool
  let delegate: (LorvexTaskDelegationAction) async -> Void

  var body: some View {
    let actions = LorvexTaskDelegationAction.available(for: task)
    if let first = actions.first {
      Group {
        if let second = actions.dropFirst().first {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.l) {
              button(first)
              button(second)
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              button(first)
              button(second)
            }
          }
        } else {
          button(first)
        }
      }
      .font(.subheadline.weight(.medium))
      .buttonStyle(.borderless)
      .disabled(isMutating)
      .listRowInsets(EdgeInsets(top: 0, leading: LorvexDesign.Spacing.m,
        bottom: 0, trailing: LorvexDesign.Spacing.m))
    }
  }

  private func button(_ action: LorvexTaskDelegationAction) -> some View {
    Button {
      Task { await delegate(action) }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: action.systemImage).accessibilityHidden(true)
        Text(MobileTaskActionCopy.delegationAction(action))
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier(
      action == .handToAssistant ? "task.detail.handToAssistant" : "task.detail.takeBack")
  }
}

/// The one size the action tiles' names share: the text's own size while
/// every word of every name fits a tile's width on one line, otherwise the
/// size at which the widest word fits, down to ``minimumScale``. A name of
/// one word ("Когда-нибудь") then stays whole on one line at the row's size,
/// rather than shrinking alone beside names drawn larger, and a name of
/// several words wraps between them.
enum MobileTaskActionLabelFit {
  /// The smallest scale the row's names take. A word still too wide at this
  /// size shrinks further on its own tile, through the tile's own minimum
  /// scale, rather than breaking.
  static let minimumScale: CGFloat = 0.7

  /// Points of a tile's text width the measurement leaves to the text
  /// layout's own line padding and rounding, so a word measured to fit does
  /// fit.
  static let layoutAllowance: CGFloat = 2

  /// The width a name has in one of `columns` equal tiles across a row
  /// `rowWidth` wide: the tile's share of the row, less the grid spacing and
  /// the tile's horizontal padding. An unmeasured (zero) row gives zero.
  static func textWidth(rowWidth: CGFloat, columns: Int) -> CGFloat {
    guard rowWidth > 0, columns > 0 else { return 0 }
    let spacing = LorvexDesign.Spacing.s * CGFloat(columns - 1)
    return (rowWidth - spacing) / CGFloat(columns) - 2 * LorvexDesign.Spacing.xs
  }

  /// 1 while the widest word of `titles` fits `width` at `size`, otherwise
  /// the scale that makes it fit, no smaller than ``minimumScale``. A zero
  /// width (not yet measured) keeps the full size.
  static func scale(titles: [String], size: CGFloat, width: CGFloat) -> CGFloat {
    guard width > 0 else { return 1 }
    let room = width - layoutAllowance
    let widest =
      titles
      .flatMap { $0.split(whereSeparator: \.isWhitespace) }
      .map { extent(of: String($0), size: size) }
      .max() ?? 0
    guard widest > room else { return 1 }
    return max(minimumScale, room / widest)
  }

  /// Whether a name takes a second line: some name of several words is wider
  /// than `width` at `size`. A name of one word never wraps (it stays whole
  /// and shrinks), and an unmeasured (zero) width reports false.
  static func wraps(titles: [String], size: CGFloat, width: CGFloat) -> Bool {
    guard width > 0 else { return false }
    let room = width - layoutAllowance
    return titles.contains { title in
      title.contains(where: \.isWhitespace) && extent(of: title, size: size) > room
    }
  }

  /// The height `lines` lines of a name take at `size`.
  static func height(lines: Int, size: CGFloat) -> CGFloat {
    #if canImport(UIKit)
      let lineHeight = UIFont.systemFont(ofSize: size, weight: .medium).lineHeight
    #else
      let font = NSFont.systemFont(ofSize: size, weight: .medium)
      let lineHeight = font.ascender - font.descender + font.leading
    #endif
    return ceil(lineHeight) * CGFloat(lines)
  }

  private static func extent(of text: String, size: CGFloat) -> CGFloat {
    #if canImport(UIKit)
      let font = UIFont.systemFont(ofSize: size, weight: .medium)
    #else
      let font = NSFont.systemFont(ofSize: size, weight: .medium)
    #endif
    return ceil((text as NSString).size(withAttributes: [.font: font]).width)
  }
}

/// How a row of action tiles draws its names: the one size they share, and
/// whether every tile keeps room for a second line because one name wraps.
struct MobileTaskActionLabelStyle: Equatable {
  var size: CGFloat
  var reservesSecondLine = false
}

/// One action in a shared strip. Only its glyph takes the accent color.
/// At a large accessibility size the name sits beside the glyph. The name is drawn at
/// `label.size`, the size its row fits every tile's name to. A name of several
/// words wraps between them onto a second line, and the row then gives every
/// name two lines of room, top aligned, so the symbols stay level
/// (`label.reservesSecondLine`); a name of one word, hyphenated or not
/// ("Когда-нибудь"), stays on one line, shrinking further only if it still
/// does not fit at that size, rather than breaking inside the word. An
/// unavailable action keeps its position and uses the secondary color.
struct MobileTaskActionTile: View {
  let title: String
  let systemImage: String
  let label: MobileTaskActionLabelStyle

  @Environment(\.isEnabled) private var isEnabled
  /// The symbol's row height. The symbol scales with the text, so a fixed
  /// height lets it spill over its name at the accessibility sizes.
  @ScaledMetric(relativeTo: .body) private var symbolHeight: CGFloat = 22

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  private var isOneWord: Bool { !title.contains(where: \.isWhitespace) }

  var body: some View {
    let stacked = !dynamicTypeSize.isAccessibilitySize
    let layout = stacked
      ? AnyLayout(VStackLayout(spacing: LorvexDesign.Spacing.xs))
      : AnyLayout(HStackLayout(spacing: LorvexDesign.Spacing.m))
    layout {
      Image(systemName: systemImage)
        .foregroundStyle(isEnabled ? LorvexDesign.Palette.accent : Color.secondary)
        .font(LorvexDesign.Typography.primaryText.weight(.semibold))
        .frame(minWidth: stacked ? nil : symbolHeight, alignment: .center)
        .frame(height: symbolHeight)
      Text(title)
        // The footnote style scaled with the text, then fitted to the row.
        .font(.system(size: label.size, weight: .medium))  // lorvex-design-token: allow
        .lineLimit(stacked ? (isOneWord ? 1 : 2) : nil)
        .minimumScaleFactor(isOneWord ? 0.7 : 1)
        .multilineTextAlignment(stacked ? .center : .leading)
        .frame(
          minHeight: label.reservesSecondLine
            ? MobileTaskActionLabelFit.height(lines: 2, size: label.size) : nil,
          alignment: .top)
    }
    .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
    .frame(maxWidth: .infinity, minHeight: 44, alignment: stacked ? .center : .leading)
    .padding(.horizontal, stacked ? LorvexDesign.Spacing.xs : LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .contentShape(Rectangle())
  }
}
