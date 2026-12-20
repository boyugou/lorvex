import AppKit
import LorvexCore
import SwiftUI

enum WorkspaceReviewLaneMetrics {
  /// Upper bound on the reading lane's width. The lane fills the window up to
  /// this cap, so a task list uses a large desktop window instead of sitting
  /// marooned in a narrow centered column; past the cap the surplus becomes
  /// balanced side margins so a row's due and tag signals never drift an arm's
  /// length from its title on an ultra-wide display.
  ///
  /// The dashboard lane shares this cap so every primary workspace (reading
  /// lists and card dashboards alike) centers at the same width — a title or
  /// row therefore keeps its left edge when switching tabs, instead of shifting
  /// because each surface centered a differently-sized column.
  static let maxWidth: CGFloat = 1180
}

enum WorkspaceDashboardLaneMetrics {
  static let maxWidth: CGFloat = WorkspaceReviewLaneMetrics.maxWidth
}

enum WorkspaceAuditLaneMetrics {
  static let maxWidth: CGFloat = 1320
}

/// Shared horizontal frame for task-review surfaces.
///
/// Use this for headers and row columns that should share one visual axis. The
/// lane fills the available width up to ``WorkspaceReviewLaneMetrics/maxWidth``
/// and then centers, so the list grows with the window on common desktop sizes
/// instead of sitting marooned in a narrow column, while the cap still bounds
/// the reading measure on ultra-wide displays. Table and calendar geometry use
/// their own wider lanes.
struct WorkspaceReviewLane<Content: View>: View {
  var alignment: Alignment = .leading
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: WorkspaceReviewLaneMetrics.maxWidth, alignment: alignment)
      .frame(maxWidth: .infinity, alignment: .center)
  }
}

/// Shared chrome for task-review and result headers.
///
/// Use this when a workspace header should align with `WorkspaceTaskColumn` and
/// carry the same quiet bar material as the primary Plan surfaces. It keeps
/// task-review pages from accumulating private header padding/background rules.
struct WorkspaceReviewHeaderChrome<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    WorkspaceReviewLane {
      content()
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .background(.bar)
  }
}

/// Shared chrome for primary Plan-surface headers.
///
/// Today, Tasks, and Calendar have different content, but their identity,
/// signals, and low-frequency controls should sit on one shared axis with the
/// same bar material and spacing. Calendar's grid can still use full width; this
/// primitive only governs the header chrome.
struct WorkspacePlanHeaderChrome<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    WorkspaceReviewHeaderChrome {
      content()
    }
  }
}

/// Horizontal metrics of a workspace header's title, shared by every surface
/// that sets a workspace's name as its large title, so the titles of all
/// workspaces start on one edge when the user switches between them.
enum WorkspaceHeaderTitleMetrics {
  /// The width of the column the glyph before a header's title is centered in.
  /// It is at least as wide as the widest SF Symbol a workspace header draws
  /// in `Typography.sectionHeader`, so a title starts one column and one gap
  /// after the header's leading edge instead of after its own symbol's width.
  /// A symbol's width follows the display scale, because it rounds to the
  /// pixel grid: the widest is the brain, 23 pt on a 2x display and 22 pt on a
  /// 1x display, where the checklist symbol is as wide.
  static let glyphColumnWidth: CGFloat = 31

  /// How far a workspace title starts from the leading edge of the detail area
  /// it heads, while that area is narrower than the reading lane's cap
  /// (``WorkspaceReviewLaneMetrics/maxWidth``): the header chrome's horizontal
  /// padding (`Spacing.l`), the glyph column, and the gap between the column
  /// and the title (`Spacing.s`). A title set without a glyph beside it, such
  /// as Today's date line, insets by this much to start on the same edge.
  static let titleInset: CGFloat =
    LorvexDesign.Spacing.l + glyphColumnWidth + LorvexDesign.Spacing.s
}

/// The glyph before a workspace header's title: an SF Symbol name, drawn in the
/// environment tint, or a list's own icon, which may be an emoji and draws as
/// text.
///
/// The glyph is centered in a column at least
/// ``WorkspaceHeaderTitleMetrics/glyphColumnWidth`` wide. SF Symbols set in one
/// face still differ in width by several points (a repeat symbol is narrower
/// than a brain), and a glyph drawn at its own width starts each workspace's
/// title at a different x. A list's icon wider than the column, such as a wide
/// symbol the list picker offers, widens its own column rather than being
/// clipped. The glyph is decoration, so VoiceOver skips it.
struct WorkspaceHeaderGlyph: View {
  let icon: String

  var body: some View {
    Group {
      if let symbol = LorvexListIconView.symbolName(for: icon) {
        Image(systemName: symbol)
          .foregroundStyle(.tint)
      } else {
        Text(icon)
      }
    }
    .font(LorvexDesign.Typography.sectionHeader)
    .frame(
      minWidth: WorkspaceHeaderTitleMetrics.glyphColumnWidth, minHeight: WorkspaceHeaderTitleMetrics.glyphColumnWidth
    )
    .background(.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous))
    .accessibilityHidden(true)
  }
}

/// Shared title/subtitle identity block for workspace headers.
///
/// The section name is a prominent large title here, not a small OS titlebar
/// string — the window's titlebar text
/// is suppressed so the name shows once, big, in the content. An optional
/// leading glyph mirrors the sidebar icon; it sits in a column of one fixed
/// width (``WorkspaceHeaderGlyph``), so every workspace's title starts on the
/// same edge.
///
/// Plan surfaces should not each tune their own title font, subtitle styling, or
/// reading width; route the common identity hierarchy through here. Workspace
/// actions belong in the window toolbar, not beside the title.
struct WorkspaceHeaderIdentity<Accessory: View>: View {
  let title: String
  let subtitle: String
  /// The glyph before the title: an SF Symbol name, or a list's own icon,
  /// which may be an emoji (see ``WorkspaceHeaderGlyph``).
  let icon: String?
  let accessibilityIdentifier: String
  let subtitleAccessibilityIdentifier: String?
  @ViewBuilder let accessory: () -> Accessory

  init(
    title: String,
    subtitle: String,
    icon: String? = nil,
    accessibilityIdentifier: String,
    subtitleAccessibilityIdentifier: String? = nil,
    @ViewBuilder accessory: @escaping () -> Accessory
  ) {
    self.title = title
    self.subtitle = subtitle
    self.icon = icon
    self.accessibilityIdentifier = accessibilityIdentifier
    self.subtitleAccessibilityIdentifier = subtitleAccessibilityIdentifier
    self.accessory = accessory
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      HStack(alignment: .center, spacing: LorvexDesign.Spacing.s) {
        if let icon {
          WorkspaceHeaderGlyph(icon: icon)
        }

        Text(title)
          .font(LorvexDesign.Typography.screenTitle.weight(.bold))
          .foregroundStyle(Color.primary)
          .lineLimit(1)
          .layoutPriority(1)

        accessory()
      }

      // A title-only header (e.g. Calendar, where the chip + picker already
      // carry the date context) passes an empty subtitle and renders no caption
      // line rather than a blank gap.
      if !subtitle.isEmpty {
        Text(subtitle)
          .font(LorvexDesign.Typography.secondaryText)
          .padding(.leading, icon == nil ? 0 : WorkspaceHeaderTitleMetrics.glyphColumnWidth + LorvexDesign.Spacing.s)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .accessibilityIdentifier(subtitleAccessibilityIdentifier ?? "\(accessibilityIdentifier).subtitle")
      }
    }
    .frame(minWidth: 240, idealWidth: 360, maxWidth: 560, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}

extension WorkspaceHeaderIdentity where Accessory == EmptyView {
  init(
    title: String,
    subtitle: String,
    icon: String? = nil,
    accessibilityIdentifier: String,
    subtitleAccessibilityIdentifier: String? = nil
  ) {
    self.init(
      title: title,
      subtitle: subtitle,
      icon: icon,
      accessibilityIdentifier: accessibilityIdentifier,
      subtitleAccessibilityIdentifier: subtitleAccessibilityIdentifier
    ) {
      EmptyView()
    }
  }
}

/// Shared reading measure for task-review lists.
///
/// Browse surfaces should not stretch a task row across an arbitrarily wide
/// window; doing so pushes due badges and hover targets away from the title and
/// makes Today, Tasks, Lists, and Calendar feel like different
/// products. The reading lane grows with the window but caps at
/// ``WorkspaceReviewLaneMetrics/maxWidth`` so task rows stay near a readable
/// desktop document width while still leaving room for bilingual titles, tags,
/// and due signals. Tables and time grids can use wider lanes because they are
/// audit/geometry surfaces rather than reading lists.
struct WorkspaceTaskColumn<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    WorkspaceReviewLane {
      content()
    }
  }
}

extension EnvironmentValues {
  @Entry var taskListHover: TaskListHover?
}

/// Only the row's backdrop and action strip observe this flag.
@MainActor @Observable
final class TaskRowHover {
  var visible = false
}

/// A stationary pointer can cross many rows during a flick. Remember
/// where it lands without repainting each row along the way. Keep this
/// per scroll view and avoid publishing scroll phases to all its rows.
@MainActor
final class TaskListHover {
  private weak var current: TaskRowHover?
  private var moving = false

  func update(_ row: TaskRowHover, inside: Bool) {
    if inside {
      guard current !== row else { return }
      if !moving { current?.visible = false }
      current = row
      if !moving { row.visible = true }
    } else if current === row {
      current = nil
      if !moving { row.visible = false }
    }
  }

  func scrollPhaseChanged(_ phase: ScrollPhase) {
    // Resting fingers alone shouldn't hide the row's actions.
    let value = phase == .interacting || phase == .decelerating || phase == .animating
    guard moving != value else { return }
    moving = value
    current?.visible = !value
  }

  func reset() {
    current?.visible = false
    current = nil
    moving = false
  }
}

/// Shared scroll/list skeleton for task-review result surfaces.
///
/// Today, Tasks, Calendar's list mode, and list details
/// all read as task review queues even when their section content differs. Keep
/// the scroll view, reading lane, row stack, and bottom breathing room here so
/// those surfaces cannot drift into slightly different geometry over time.
///
/// Passing `taskNavigation` additionally layers arrow-key row traversal onto
/// the list (see ``WorkspaceTaskArrowKeyNavigation``), built from the
/// `AppStore`'s selection API for the surface. `nil` (the default) leaves the
/// list inert to arrow keys, as the initial-loading placeholder, which has no
/// rows to traverse, wants.
struct WorkspaceReviewList<Content: View>: View {
  var bottomPadding: CGFloat = LorvexDesign.Spacing.l
  var taskNavigation: WorkspaceTaskArrowKeyNavigation? = nil
  /// The All Tasks preview has at most ten open tasks and three fold
  /// headers while folded. Measure them together so the scroll thumb is
  /// stable. Expanded groups supply their own lazy stacks below it.
  var previewIDs: [LorvexTask.ID]? = nil
  /// Only a single selection in the main Tasks pane opens a task we
  /// should follow. A batch can have a selection anchor far off screen.
  var revealInspectorSelection = false
  var searchContext: TaskSearchPosition.Context? = nil
  @Environment(MainWindowLayout.self) private var mainLayout: MainWindowLayout?
  @State private var interruptedReveal = false
  @State private var hover = TaskListHover()
  @State private var readingPosition = ScrollPosition()
  @ViewBuilder let content: () -> Content

  var body: some View {
    ScrollViewReader { proxy in
      LorvexScrollView {
        WorkspaceTaskColumn {
          Group {
            if let previewIDs {
              VStack(alignment: .leading, spacing: 0) { content() }
                .modifier(PreviewReadingPosition(ids: previewIDs, position: $readingPosition))
                .transition(.identity)
            } else {
              LazyVStack(alignment: .leading, spacing: 0) { content() }
                .transition(.identity)
            }
          }
          .padding(.bottom, bottomPadding)
        }
      }
      .environment(\.taskListHover, hover)
      .scrollPosition($readingPosition)
      .modifier(TaskSearchPosition(search: searchContext, proxy: proxy, position: $readingPosition))
      .onScrollPhaseChange { _, phase in
        hover.scrollPhaseChanged(phase)
        if phase == .interacting || phase == .tracking, mainLayout?.inspectorIsOpening == true {
          interruptedReveal = true
        }
      }
      .onDisappear { hover.reset() }
      // Earlier titles can wrap as the inspector takes its column. Reveal
      // the selected row once at the settled width. A nil anchor leaves
      // an already visible row in place and moves a clipped one just enough.
      .onChange(of: mainLayout?.inspectorStandsOpen) { _, opened in
        guard opened == true else { return }
        defer { interruptedReveal = false }
        guard revealInspectorSelection, !interruptedReveal, let taskNavigation,
          let id = taskNavigation.selectedTaskID, taskNavigation.orderedTaskIDs.contains(id)
        else { return }
        proxy.scrollTo(id, anchor: nil)
      }
      .modifier(WorkspaceTaskArrowKeyNavigationModifier(navigation: taskNavigation, proxy: proxy))
    }
  }
}

// MARK: - Arrow-key row traversal

/// A step ``WorkspaceReviewList``'s arrow-key layer can move by. The vertical
/// arrow directions collapse to `.previous`/`.next` (SwiftUI's
/// `.onMoveCommand` gives left/right no meaning on a vertical list), and
/// Home/End map to `.first`/`.last`.
enum WorkspaceTaskArrowKeyStep {
  case previous
  case next
  case first
  case last
}

/// Pure row-traversal math for ``WorkspaceReviewList``'s arrow-key layer,
/// factored out of the view so it is unit-testable without SwiftUI.
enum WorkspaceTaskArrowKeyMovement {
  /// The row a `step` should move to from `anchor`, or `nil` when there's
  /// nowhere to go: `orderedIDs` is empty, or `.previous`/`.next` is already
  /// at that edge (movement never wraps, matching Finder/Mail list
  /// navigation).
  ///
  /// `.previous`/`.next` with no anchor, or an anchor no longer present in
  /// `orderedIDs` (e.g. filtered out since it was set), starts from the first
  /// row rather than failing — an arrow press should always land somewhere
  /// while rows exist.
  static func target(
    for step: WorkspaceTaskArrowKeyStep,
    anchor: LorvexTask.ID?,
    orderedIDs: [LorvexTask.ID]
  ) -> LorvexTask.ID? {
    guard !orderedIDs.isEmpty else { return nil }
    switch step {
    case .first:
      return orderedIDs.first
    case .last:
      return orderedIDs.last
    case .previous:
      guard let anchor, let index = orderedIDs.firstIndex(of: anchor) else { return orderedIDs.first }
      guard index > 0 else { return nil }
      return orderedIDs[index - 1]
    case .next:
      guard let anchor, let index = orderedIDs.firstIndex(of: anchor) else { return orderedIDs.first }
      guard index < orderedIDs.count - 1 else { return nil }
      return orderedIDs[index + 1]
    }
  }
}

/// Wires arrow-key row traversal onto a ``WorkspaceReviewList``.
///
/// `orderedTaskIDs` is the surface's rows in display order — the same basis
/// shift-click range-selection uses (`AppStore.orderedTaskIDs(on:)`)
/// — and `selectedTaskID` is the current anchor
/// (`AppStore.selectedTaskID`). `selectOnly` mirrors a plain click (replace
/// the selection with one row and open its detail —
/// `AppStore.selectOnlyTask(_:on:)`); `extendSelection` mirrors a shift-click
/// (grow the range from the anchor — `AppStore.extendTaskSelection(on:to:)`).
struct WorkspaceTaskArrowKeyNavigation {
  let orderedTaskIDs: [LorvexTask.ID]
  let selectedTaskID: LorvexTask.ID?
  let selectOnly: (LorvexTask.ID) -> Void
  let extendSelection: (LorvexTask.ID) -> Void
}

private struct WorkspaceTaskRowFocus {
  let row: FocusState<LorvexTask.ID?>.Binding
  let pendingRowID: LorvexTask.ID?
}

private struct WorkspaceTaskRowFocusKey: EnvironmentKey {
  static var defaultValue: WorkspaceTaskRowFocus? { nil }
}

private extension EnvironmentValues {
  var workspaceTaskRowFocus: WorkspaceTaskRowFocus? {
    get { self[WorkspaceTaskRowFocusKey.self] }
    set { self[WorkspaceTaskRowFocusKey.self] = newValue }
  }
}

private struct WorkspaceTaskRowFocusTarget: ViewModifier {
  let id: LorvexTask.ID
  @Environment(\.workspaceTaskRowFocus) private var focus

  @ViewBuilder
  func body(content: Content) -> some View {
    if let focus {
      let requested = focus.pendingRowID == id
      content
        .focused(focus.row, equals: id)
        // A distant destination can be created midway through a keyboard
        // jump. Only that row needs to track the moving viewport.
        .background {
          if requested {
            Color.clear
              .allowsHitTesting(false)
              .onGeometryChange(for: Bool.self) { proxy in
                guard let viewport = proxy.bounds(of: .scrollView) else { return false }
                return CGRect(origin: .zero, size: proxy.size).intersects(viewport)
              } action: { visible in
                if visible { focus.row.wrappedValue = id }
              }
          }
        }
    } else {
      content
    }
  }
}

/// Layers arrow-key traversal onto a scrollable task list.
///
/// ↑/↓ move `navigation.selectedTaskID` to the adjacent row (a plain click);
/// Home/End jump to the first/last row. Holding Shift extends the selection
/// from the anchor instead (a shift-click). SwiftUI's `.onMoveCommand`
/// collapses the Shift-modified AppKit selectors (`moveUpAndModifySelection:`)
/// into the same `MoveCommandDirection` as the plain ones and doesn't surface
/// modifiers on `KeyPress` either for `.onKeyPress`'s zero-argument overload,
/// so Shift is read directly off `NSEvent.modifierFlags` at the moment the
/// command fires — the same trick ``WorkspaceSelectableTaskRow`` already uses
/// for its click modifiers, since SwiftUI's gesture/command APIs don't
/// otherwise surface them.
///
/// `keyboardEdge` tracks the far end of an in-progress Shift sequence:
/// `extendSelection` intentionally leaves the anchor (`selectedTaskID`) fixed
/// so repeated Shift-clicks/arrows keep growing the same range from it, so the
/// *next* target must be computed from where the last arrow press landed, not
/// from the anchor. It resyncs to `selectedTaskID` whenever that changes for
/// any other reason (a click, Tab+Return elsewhere), so a stale edge from a
/// previous Shift sequence can't leak into a new one.
private struct WorkspaceTaskArrowKeyNavigationModifier: ViewModifier {
  let navigation: WorkspaceTaskArrowKeyNavigation?
  let proxy: ScrollViewProxy

  @State private var keyboardEdge: LorvexTask.ID?
  @FocusState private var focusedRowID: LorvexTask.ID?
  @State private var pendingFocusID: LorvexTask.ID?

  func body(content: Content) -> some View {
    let focus = WorkspaceTaskRowFocus(row: $focusedRowID, pendingRowID: pendingFocusID)
    return
      content
      .environment(\.workspaceTaskRowFocus, navigation == nil ? nil : focus)
      .onMoveCommand { direction in
        guard let navigation else { return }
        let step: WorkspaceTaskArrowKeyStep
        switch direction {
        case .up: step = .previous
        case .down: step = .next
        default: return
        }
        move(to: step, navigation: navigation, extending: NSEvent.modifierFlags.contains(.shift))
      }
      .onKeyPress(.home) {
        guard let navigation else { return .ignored }
        move(to: .first, navigation: navigation, extending: NSEvent.modifierFlags.contains(.shift))
        return .handled
      }
      .onKeyPress(.end) {
        guard let navigation else { return .ignored }
        move(to: .last, navigation: navigation, extending: NSEvent.modifierFlags.contains(.shift))
        return .handled
      }
      .onChange(of: navigation?.selectedTaskID) { _, newValue in
        keyboardEdge = newValue
        if pendingFocusID != newValue { pendingFocusID = nil }
      }
      .onChange(of: focusedRowID) { _, target in
        if let target {
          keyboardEdge = target
          pendingFocusID = nil
        }
      }
  }

  private func move(
    to step: WorkspaceTaskArrowKeyStep, navigation: WorkspaceTaskArrowKeyNavigation, extending: Bool
  ) {
    guard
      let target = WorkspaceTaskArrowKeyMovement.target(
        for: step,
        anchor: keyboardEdge ?? focusedRowID ?? navigation.selectedTaskID,
        orderedIDs: navigation.orderedTaskIDs)
    else { return }
    keyboardEdge = target
    pendingFocusID = target
    if extending {
      navigation.extendSelection(target)
    } else {
      navigation.selectOnly(target)
    }
    // Bring the target into view before the next key press can activate it.
    proxy.scrollTo(target, anchor: nil)
  }
}

extension View {
  func workspaceTaskRowFocusTarget(_ id: LorvexTask.ID) -> some View {
    modifier(WorkspaceTaskRowFocusTarget(id: id))
  }

  /// Layers the same arrow-key row traversal onto a scroll view that lays out
  /// its own rows instead of using ``WorkspaceReviewList`` (Today's main
  /// column). Each row must carry its task id as its view identity, as a
  /// `ForEach` over tasks does, so `proxy` can scroll to the row a press lands on.
  func workspaceTaskArrowKeyNavigation(
    _ navigation: WorkspaceTaskArrowKeyNavigation?, proxy: ScrollViewProxy
  ) -> some View {
    modifier(WorkspaceTaskArrowKeyNavigationModifier(navigation: navigation, proxy: proxy))
  }
}

/// Shared card measure for dashboard-like surfaces.
///
/// This is wider than the task review lane because cards, split summaries, and
/// heatmaps need more horizontal air than text rows, but it still prevents
/// reflective surfaces from stretching cards across an entire desktop window.
struct WorkspaceDashboardLane<Content: View>: View {
  var alignment: Alignment = .leading
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: WorkspaceDashboardLaneMetrics.maxWidth, alignment: alignment)
      .frame(maxWidth: .infinity, alignment: .center)
  }
}

/// Shared chrome for dashboard-like workspace headers.
///
/// Use this when a header should align with dashboard cards, heatmaps, or split
/// insight canvases instead of the narrower task-review reading lane.
struct WorkspaceDashboardHeaderChrome<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    WorkspaceDashboardLane {
      content()
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .background(.bar)
  }
}

/// Shared wide measure for audit surfaces such as sortable tables.
///
/// Audit views need more width than review rows because columns must be
/// comparable, but they still should not become an unbounded full-window sheet
/// on large desktop displays. Use this for table-like surfaces that need calm
/// framing without adopting the narrower task reading measure.
struct WorkspaceAuditLane<Content: View>: View {
  var alignment: Alignment = .leading
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: WorkspaceAuditLaneMetrics.maxWidth, alignment: alignment)
      .frame(maxWidth: .infinity, alignment: .center)
  }
}
