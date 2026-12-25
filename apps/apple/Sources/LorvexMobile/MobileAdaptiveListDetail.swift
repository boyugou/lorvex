import LorvexCore
import SwiftUI

/// Width-responsive list+detail container for the iPad regular-width workspaces.
///
/// iPad portrait is still `horizontalSizeClass == .regular`, so size class alone
/// cannot tell a roomy landscape canvas apart from a cramped portrait one. This
/// view measures the actual available width and picks a layout from it:
///
/// - **Wide** (`width >= widthThreshold`, landscape / full-screen iPad): the
///   side-by-side `HStack { list · Divider · detail-or-placeholder }`. The
///   detail is told it is a pane (`mobileDetailPresentation`), so the bar
///   keeps the list's title and toolbar and the detail shows its actions in
///   its own content.
/// - **Narrow** (portrait, Split View, Slide Over): the `list` full-width;
///   selecting a row pushes `detail` onto the enclosing navigation stack via
///   `navigationDestination(item:)`, and the system back button pops it (which
///   clears the selection).
///
/// The container always sits inside a navigation stack: a tab's own stack, or
/// the Tasks stack that pushed the workspace from the Tasks home. It never
/// opens a `NavigationStack` of its own, around the list or around the
/// detail: a stack nested inside a pushed destination leaves the enclosing
/// stack's push undone (the workspace never appears), whether the nested
/// stack exists from the destination's first, zero-size evaluation or only
/// once a selection arrives. The width is read from a `GeometryReader`, which
/// reports what the container proposes and never what either layout wants;
/// the token sizes it reports for a transition's zero-size pass and an
/// ideal-size pass are ignored, and until a real width arrives the size class
/// picks the layout, so a screen beneath a push, which only ever sees those
/// passes, keeps the layout its window calls for instead of swapping in the
/// narrow one, which would push its selection a second time.
///
/// A host that names a `first` item never shows an empty pane: while nothing is
/// chosen, the wide layout selects it. That choice is the layout's and not the
/// person's, so a narrow width drops it instead of pushing its page.
///
/// A single `selection` binding drives both modes, so rotating wide↔narrow keeps
/// the selection and renders the detail in whichever shape the new width calls
/// for. Allow at least 320 points for rows and 380 for detail at the default
/// text size. Larger text needs more room for both titles and actions.
@MainActor
struct MobileAdaptiveListDetail<ID: Hashable, List: View, Detail: View, Placeholder: View>: View {
  /// Width at or above which the side-by-side layout is used; below it, the
  /// list is full-width and the detail is pushed onto the enclosing stack.
  @ScaledMetric(relativeTo: .body) private var widthThreshold: CGFloat = 700

  @Binding var selection: ID?
  private let first: ID?
  private let listOnly: Bool
  private let list: List
  private let detail: (ID) -> Detail
  private let placeholder: Placeholder
  /// The last real width measured, or nil before the first real layout.
  @State private var measuredWidth: CGFloat?
  /// The item the wide layout selected on its own.
  @State private var preselected: ID?
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  /// Sensible list width for the wide (side-by-side) layout. Mirrors the
  /// constraints the hand-rolled Tasks split used so rows keep their density.
  private let listMinWidth: CGFloat = 320
  private let listIdealWidth: CGFloat = 380
  private let listMaxWidth: CGFloat = 460

  init(
    selection: Binding<ID?>,
    first: ID? = nil,
    listOnly: Bool = false,
    @ViewBuilder list: () -> List,
    @ViewBuilder detail: @escaping (ID) -> Detail,
    @ViewBuilder placeholder: () -> Placeholder
  ) {
    self._selection = selection
    self.first = first
    self.listOnly = listOnly
    self.list = list()
    self.detail = detail
    self.placeholder = placeholder()
  }

  /// Widths below this are a token evaluation, not a layout: the zero a
  /// navigation transition proposes to a screen beneath the top one, the
  /// zero-size first pass of a pushed screen, or the ten points a
  /// `GeometryReader` reports for an ideal-size pass. They are never stored.
  private static var tokenWidth: CGFloat { 100 }

  private var isWide: Bool {
    guard let measuredWidth else { return horizontalSizeClass == .regular }
    return measuredWidth >= max(700, widthThreshold)
  }

  var body: some View {
    // Measured on the reader's content, which is sized to the proposal, not
    // on a layer in a stack beside the layouts: a stack proposes its union to
    // that layer, so under an ideal-size pass it measured the wide layout's
    // own ideal width, a real-looking value that swapped in the narrow layout.
    GeometryReader { proxy in
      Group {
        if isWide {
          wideBody
        } else {
          narrowBody
        }
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.width
      } action: { width in
        guard width >= Self.tokenWidth else { return }
        measuredWidth = width
      }
    }
    .onChange(of: isWide && !listOnly && measuredWidth != nil && selection == nil ? first : nil, initial: true) {
      _, first in
      guard let first else { return }
      preselected = first
      selection = first
    }
    .onChange(of: isWide) { _, wide in
      guard !wide, let preselected else { return }
      if selection == preselected { selection = nil }
      self.preselected = nil
    }
  }

  /// What the narrow layout pushes: the person's own choice.
  private var pushed: Binding<ID?> {
    Binding(get: { selection == preselected ? nil : selection }, set: { selection = $0 })
  }

  private var wideBody: some View {
    HStack(spacing: 0) {
      // Keep the same list and scroll position when there is no individual
      // detail to show. The wider column includes the list's own insets.
      list
        .frame(minWidth: listMinWidth, idealWidth: listIdealWidth, maxWidth: listOnly ? 800 : listMaxWidth)

      if !listOnly {
        Divider()

        Group {
          if let selection {
            // One identity per item: text typed into a composer for one task
            // must not stay open over the next and be saved to it.
            detail(selection)
              .id(selection)
          } else {
            placeholder
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.mobileDetailPresentation, .pane)
      }
    }
    .frame(maxWidth: .infinity)
    // One ground under both panes and the divider, so the divider is the only
    // seam. It runs under the bar, where the divider does not reach and the
    // window would show as a white line between the panes.
    .background(LorvexDesign.Palette.groupedBackground)
    // The Tasks home caps its own content at a readable width through scroll
    // content margins, and a workspace pushed from it inherits them. Each
    // pane here is already narrower than that cap, so the panes go back to
    // the system margins or the list's rows would be squeezed into a third
    // of their column.
    .mobileSystemContentMargins()
  }

  private var narrowBody: some View {
    list
      .navigationDestination(item: pushed) { id in
        detail(id)
      }
  }
}
