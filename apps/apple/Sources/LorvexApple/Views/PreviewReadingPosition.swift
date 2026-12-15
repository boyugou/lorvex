import LorvexCore
import SwiftUI

/// A lazy list already preserves its visible rows as tasks arrive. The
/// folded All Tasks preview measures its ten rows up front, so a change
/// above the viewport would otherwise move the task under the pointer.
struct PreviewTaskBounds: PreferenceKey {
  typealias Value = [(LorvexTask.ID, Anchor<CGRect>)]
  static var defaultValue: Value { [] }

  static func reduce(value: inout Value, nextValue: () -> Value) {
    value += nextValue()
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

  let ids: [LorvexTask.ID]
  @Binding var position: ScrollPosition

  // Only the next change to the task order needs this information.
  // Publishing it as view state would update the stack on every row
  // boundary crossed by the trackpad.
  @MainActor private final class ReadingPrefix {
    var ids: ArraySlice<LorvexTask.ID> = []
  }

  @State private var prefix = ReadingPrefix()

  func body(content: Content) -> some View {
    let movesLeadingRows = !ids.starts(with: prefix.ids)
    content
      .environment(\.tracksTaskPreview, true)
      // When rows arrive above us, move the content and the viewport
      // together. Visible changes below that point keep their animation.
      .transaction(value: ids) { transaction in
        if movesLeadingRows { transaction.animation = nil }
      }
      .backgroundPreferenceValue(PreviewTaskBounds.self) { anchors in
        GeometryReader { geometry in
          let rows = anchors.map { Row(id: $0.0, frame: geometry[$0.1]) }
          Color.clear
            .onGeometryChange(for: ArraySlice<LorvexTask.ID>.self) { proxy in
              let offset = -proxy.frame(in: .scrollView).minY
              guard offset > 0 else { return [] }
              let count = rows.prefix { $0.frame.maxY <= offset }.count + 1
              return ids.prefix(count)
            } action: { leadingIDs in
              prefix.ids = leadingIDs
            }
            .onChange(of: rows) { before, after in
              let offset = -geometry.frame(in: .scrollView).minY
              if let target = Self.target(before: before, after: after, offset: offset) {
                position.scrollTo(y: target)
              }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
  }

  static func target(before: [Row], after: [Row], offset: CGFloat) -> CGFloat? {
    // At the top the newest task belongs in view. Don't fight the
    // window or inspector resizing, or follow a task moving in a sort.
    guard offset > 0, let first = before.first(where: { $0.frame.maxY > offset }),
      first.frame.width == after.first?.frame.width
    else { return nil }
    let oldIDs = before.map(\.id)
    let newIDs = after.map(\.id)
    guard oldIDs != newIDs, oldIDs.filter(newIDs.contains) == newIDs.filter(oldIDs.contains)
    else { return nil }
    for row in before where row.frame.maxY > offset {
      guard let kept = after.first(where: { $0.id == row.id }) else { continue }
      let delta = kept.frame.minY - row.frame.minY
      return abs(delta) < 0.5 ? nil : max(0, offset + delta)
    }
    return nil
  }
}
