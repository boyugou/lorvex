import LorvexCore
import SwiftUI

/// A lazy list already preserves its visible rows as tasks arrive. The
/// folded All Tasks preview measures its ten rows up front, so a change
/// above the viewport would otherwise move the task under the pointer.
struct PreviewTaskBounds: PreferenceKey {
  struct Value {
    var rows: [(LorvexTask.ID, Anchor<CGRect>)] = []
    var backlog: Anchor<CGRect>?
  }

  static var defaultValue: Value { .init() }

  static func reduce(value: inout Value, nextValue: () -> Value) {
    let next = nextValue()
    value.rows += next.rows
    if let backlog = next.backlog { value.backlog = backlog }
  }
}

extension EnvironmentValues {
  @Entry var tracksTaskPreview = false
}

struct PreviewReadingPosition: ViewModifier {
  struct Row: Equatable {
    let id: LorvexTask.ID
    let frame: CGRect
  }

  struct Preview: Equatable {
    let rows: [Row]
    let backlogStart: CGFloat?
  }

  let ids: [LorvexTask.ID]
  @Binding var position: ScrollPosition

  // Only the next change to the task order needs this information.
  // Publishing it as view state would update the stack on every row
  // boundary crossed by the trackpad.
  private struct Leading: Equatable {
    var ids: ArraySlice<LorvexTask.ID> = []
    var offset: CGFloat = 0
  }

  @MainActor private final class ReadingPrefix {
    var last = Leading()
  }

  @State private var prefix = ReadingPrefix()

  func body(content: Content) -> some View {
    // Capture this before layout. By the time the frames change SwiftUI
    // may have moved the scroll view to keep a lazy row in place.
    let previousOffset = prefix.last.offset
    let movesLeadingRows = !ids.starts(with: prefix.last.ids)
    content
      .environment(\.tracksTaskPreview, true)
      // When rows arrive above us, move the content and the viewport
      // together. Visible changes below that point keep their animation.
      .transaction(value: ids) { transaction in
        if movesLeadingRows { transaction.animation = nil }
      }
      .backgroundPreferenceValue(PreviewTaskBounds.self) { anchors in
        GeometryReader { geometry in
          let rows = anchors.rows.map { Row(id: $0.0, frame: geometry[$0.1]) }
          let preview = Preview(rows: rows, backlogStart: anchors.backlog.map { geometry[$0].maxY })
          Color.clear
            .onGeometryChange(for: Leading.self) { proxy in
              let offset = -proxy.frame(in: .scrollView).minY
              guard offset > 0 else { return Leading() }
              let count = rows.prefix { $0.frame.maxY <= offset }.count + 1
              return Leading(ids: ids.prefix(count), offset: preview.backlogStart == nil ? 0 : offset)
            } action: { leadingIDs in
              prefix.last = leadingIDs
            }
            .onChange(of: preview) { before, after in
              let offset = -geometry.frame(in: .scrollView).minY
              if let target = Self.target(
                before: before, after: after, previousOffset: previousOffset, offset: offset
              ) {
                position.scrollTo(y: target)
              }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
  }

  static func target(
    before: Preview, after: Preview, previousOffset: CGFloat, offset: CGFloat
  ) -> CGFloat? {
    // Leave a new task visible at the top. A change of column width
    // belongs to the window or inspector, not a task insertion.
    guard offset > 0, let first = before.rows.first,
      first.frame.width == after.rows.first?.frame.width
    else { return nil }

    if let old = before.backlogStart, let new = after.backlogStart, previousOffset > new {
      // The lazy stack has already compensated for changes inside it.
      // Only the change in height ABOVE it is missing, for example when
      // a two-line task pushes a one-line task across the disclosure.
      return old == new ? nil : max(0, offset + new - old)
    }

    let oldIDs = before.rows.map(\.id)
    let newIDs = after.rows.map(\.id)
    guard oldIDs != newIDs, oldIDs.filter(newIDs.contains) == newIDs.filter(oldIDs.contains)
    else { return nil }

    let retained = before.rows.filter { newIDs.contains($0.id) }
    var anchor = retained.first { $0.frame.maxY > offset }
    if anchor == nil, before.backlogStart != nil, after.backlogStart != nil {
      // The last preview row may have crossed the disclosure. While
      // the header is still visible, the preceding row shares the
      // displacement of the tasks that stayed below it.
      anchor = retained.last
    }
    guard let anchor, let kept = after.rows.first(where: { $0.id == anchor.id }) else { return nil }
    let delta = kept.frame.minY - anchor.frame.minY
    return abs(delta) < 0.5 ? nil : max(0, offset + delta)
  }
}
