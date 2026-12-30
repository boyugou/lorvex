import SwiftUI

#if os(iOS) || os(macOS)
  /// A read-only note about the plan, distinct from the live action below it.
  /// Pending decisions belong outside this fold, even when they share its marker.
  public struct LorvexBriefingDisclosure<Content: View>: View {
    private let title: String
    private let time: String?
    private let content: () -> Content
    @State private var expanded = true

    public init(title: String, time: String?, @ViewBuilder content: @escaping () -> Content) {
      self.title = title
      self.time = time
      self.content = content
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Button {
          lorvexAnimated(LorvexDesign.Motion.quick) { expanded.toggle() }
        } label: {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
                heading
              }.fixedSize()
              VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
                heading
              }.fixedSize(horizontal: false, vertical: true)
            }
            LorvexDisclosureChevron(isExpanded: expanded)
              .imageScale(.small)
          }
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          #if os(iOS)
            .frame(minHeight: 44)
          #endif
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .lorvexFoldState(isExpanded: expanded)
        .accessibilityIdentifier("today.briefing.disclosure")
        if expanded { content() }
      }
    }

    @ViewBuilder
    private var heading: some View {
      Text(title).fontWeight(.semibold)
      if let time { Text(verbatim: time).monospacedDigit() }
    }
  }
#endif
