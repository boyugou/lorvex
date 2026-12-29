import SwiftUI

/// Calendar and Review share the same native switch. A toolbar refresh during a
/// press must leave the pressed segment alone, but the action must always use
/// the current page (including the newly selected calendar day).
struct MobilePeriodPicker<Mode: CaseIterable & Hashable & Sendable>: View {
  let label: String
  let identifier: String
  let maximum: CGFloat
  let selection: Mode
  let title: (Mode) -> String
  let select: (Mode) -> Void

  var body: some View {
    let modes = Array(Mode.allCases)
    Group {
      #if os(iOS)
        PeriodSegments(
          titles: modes.map(title), selection: modes.firstIndex(of: selection),
          select: { index in
            if modes.indices.contains(index) { select(modes[index]) }
          })
      #else
        Picker(label, selection: Binding(get: { selection }, set: select)) {
          ForEach(modes, id: \.self) { mode in Text(title(mode)).tag(mode) }
        }
        .pickerStyle(.segmented)
      #endif
    }
    .mobilePeriodWidth(modes.count, maximum: maximum)
    .accessibilityLabel(label)
    .accessibilityIdentifier(identifier)
  }
}

#if os(iOS)
  private struct PeriodSegments: UIViewRepresentable {
    let titles: [String]
    let selection: Int?
    let select: (Int) -> Void

    @MainActor
    final class Coordinator: NSObject {
      var select: (Int) -> Void
      var appliedSelection: Int?

      init(select: @escaping (Int) -> Void) { self.select = select }

      @objc func changed(_ sender: UISegmentedControl) {
        select(sender.selectedSegmentIndex)
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    func makeUIView(context: Context) -> UISegmentedControl {
      let control = UISegmentedControl(items: titles)
      control.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .valueChanged)
      return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
      let coordinator = context.coordinator
      coordinator.select = select
      // The cases are fixed. On rotation Day can become 3 Days in place.
      for (index, title) in titles.enumerated() where control.titleForSegment(at: index) != title {
        control.setTitle(title, forSegmentAt: index)
      }
      // Comparing against the last model value avoids resetting an in-flight
      // UIKit selection when the share payload or the visible events arrive.
      if coordinator.appliedSelection != selection {
        coordinator.appliedSelection = selection
        control.selectedSegmentIndex = selection ?? UISegmentedControl.noSegment
      }
    }
  }
#endif

extension View {
  /// The width of a Day / Week / Month switch: what its words need, with room for a thumb where
  /// they are one character long, and never more than the maximum.
  ///
  /// It is one number for every proposal. Given a range, the navigation bar of iOS 18 took the
  /// narrow end on one visit to a page and the wide end on the next.
  func mobilePeriodWidth(_ periods: Int, maximum: CGFloat) -> some View {
    MobilePeriodWidthLayout(minimum: CGFloat(periods) * 72, maximum: maximum) { self }
  }
}

private struct MobilePeriodWidthLayout: Layout {
  let minimum: CGFloat
  let maximum: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let control = subviews.first else { return .zero }
    let width = min(max(control.sizeThatFits(.unspecified).width, minimum), maximum)
    return CGSize(width: width, height: control.sizeThatFits(.init(width: width, height: nil)).height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
  }
}
