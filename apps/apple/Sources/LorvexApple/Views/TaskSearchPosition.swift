import LorvexCore
import SwiftUI

extension EnvironmentValues {
  @Entry var measuringSearchOrigin = false
}

struct TaskSearchBounds: PreferenceKey {
  typealias Value = [(LorvexTask.ID, Anchor<CGRect>)]
  static var defaultValue: Value { [] }
  static func reduce(value: inout Value, nextValue: () -> Value) {
    value += nextValue()
  }
}

/// Sample visible rows only during the first typing pause. Asking a lazy
/// stack for bounds throughout normal scrolling can defeat virtualization.
struct TaskSearchPosition: ViewModifier {
  struct Context {
    let query: String
    let typing: Bool
    let includes: (LorvexTask.ID) -> Bool
  }

  let search: Context?
  let proxy: ScrollViewProxy
  @Binding var position: ScrollPosition

  struct Origin: Equatable {
    let id: LorvexTask.ID
    let anchor: CGFloat
  }

  @State private var origin: Origin?

  func body(content: Content) -> some View {
    if let search {
      let capture = search.typing && search.query.isEmpty
      content
        .environment(\.measuringSearchOrigin, capture)
        .backgroundPreferenceValue(TaskSearchBounds.self) { rows in
          if capture {
            GeometryReader { geometry in
              let candidate = Self.origin(rows: rows.map { ($0.0, geometry[$0.1]) }, height: geometry.size.height)
              Color.clear
                .onChange(of: candidate, initial: true) { _, value in
                  if let value { origin = value }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
          }
        }
        .onChange(of: search.query) { _, newQuery in
          // The task may have moved to a different list, been deleted
          // or fallen outside the loaded pages while the search was open.
          if newQuery.isEmpty, let origin, search.includes(origin.id) {
            proxy.scrollTo(origin.id, anchor: UnitPoint(x: 0, y: origin.anchor))
          } else {
            position.scrollTo(edge: .top)
          }
          if newQuery.isEmpty { origin = nil }
        }
        .onChange(of: search.typing) { _, active in
          if !active && search.query.isEmpty { origin = nil }
        }
    } else {
      content
    }
  }

  static func origin(rows: [(LorvexTask.ID, CGRect)], height: CGFloat) -> Origin? {
    guard height > 0,
      let row = rows.filter({ $0.1.height > 0 && $0.1.minY >= 0 && $0.1.maxY <= height && $0.1.height < height })
        .min(by: { abs($0.1.midY - height / 2) < abs($1.1.midY - height / 2) })
    else { return nil }
    // scrollTo aligns the same fraction of the row with that fraction
    // of the viewport. Solve for the fraction that keeps this row still.
    return Origin(id: row.0, anchor: row.1.minY / (height - row.1.height))
  }
}

@MainActor
final class TaskTableViewport {
  private weak var scroll: NSScrollView?
  // NSTableView refines row heights as cells appear. Preserve the task
  // and its distance from the window, not the old document offset.
  private var saved: (id: LorvexTask.ID, offset: CGFloat)?
  private var move: Task<Void, Never>?

  func remember(_ tasks: [LorvexTask]) {
    saved = nil
    guard let scroll, let table = scroll.documentView as? NSTableView else { return }
    let clip = scroll.contentView
    guard clip.bounds.minY + clip.contentInsets.top > 0 else { return }
    let index = table.row(at: CGPoint(x: table.bounds.midX, y: table.visibleRect.midY))
    guard tasks.indices.contains(index) else { return }
    saved = (tasks[index].id, table.rect(ofRow: index).minY - clip.bounds.minY)
  }

  func move(toResults: Bool, tasks: [LorvexTask]) {
    move?.cancel()
    let anchor = toResults ? nil : saved
    // Wait for the table to apply the row diff before resolving the ID.
    move = Task { @MainActor [weak self] in
      guard !Task.isCancelled, let scroll = self?.scroll,
        let table = scroll.documentView as? NSTableView
      else { return }
      let clip = scroll.contentView
      @MainActor func place(_ y: CGFloat) {
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
      }
      guard let anchor, let index = tasks.firstIndex(where: { $0.id == anchor.id }),
        index < table.numberOfRows
      else {
        place(-clip.contentInsets.top)
        return
      }
      // First realize the target. Placing it can then expose unmeasured
      // neighbours above it. Resolve those before the final alignment.
      table.scrollRowToVisible(index)
      for _ in 0..<3 {
        table.layoutSubtreeIfNeeded()
        let target = table.rect(ofRow: index).minY - anchor.offset
        if abs(clip.bounds.minY - target) < 0.5 { break }
        place(target)
      }
      let placed = clip.bounds.origin
      await Task.yield()
      guard !Task.isCancelled, clip.bounds.origin == placed, index < table.numberOfRows else { return }
      table.layoutSubtreeIfNeeded()
      place(table.rect(ofRow: index).minY - anchor.offset)
    }
  }

  /// Only the first title needs a marker. Its enclosing scroll view
  /// survives cell reuse, even when the first row scrolls out of view.
  struct Anchor: NSViewRepresentable {
    let viewport: TaskTableViewport
    final class Marker: NSView {
      weak var viewport: TaskTableViewport?
      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, let scroll = enclosingScrollView,
          let table = scroll.documentView as? NSTableView
        else { return }
        viewport?.scroll = scroll
        // When the last search hit disappears, a legacy scrollbar
        // gives its width back. Distributing that space across capped
        // columns isn't reversible. Let the flexible title absorb it
        // first, then use the other columns for larger window resizes.
        table.columnAutoresizingStyle = .reverseSequentialColumnAutoresizingStyle
      }
    }
    func makeNSView(context: Context) -> Marker {
      let marker = Marker()
      marker.viewport = viewport
      return marker
    }
    func updateNSView(_ marker: Marker, context: Context) {}
  }
}
