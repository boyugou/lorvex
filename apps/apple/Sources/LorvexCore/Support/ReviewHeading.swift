#if os(macOS)
  import SwiftUI

  /// The date, writing column and planning rail have the same anchors in both
  /// modes. Async activity and agenda reads cannot change the page width.
  public struct ReviewPageLayout {
    /// From the pane's leading edge to the page's text: a row's margin, its
    /// padding, its 24 pt circle and the gap after it, so the date starts where
    /// every other page's title does.
    public static let leading = LorvexDesign.Spacing.l + LorvexDesign.Spacing.s + 24 + LorvexDesign.Spacing.m
    public static let trailing = LorvexDesign.Spacing.xl

    public let wide: Bool
    public let width: CGFloat
    public let contextWidth: CGFloat?

    public init(width: CGFloat, typeSize: DynamicTypeSize) {
      wide = width >= 860 && typeSize < .xxLarge
      self.width = max(0, min(wide ? 1060 : 660, width - Self.leading - Self.trailing))
      contextWidth = wide ? min(338, width * 0.31) : nil
    }
  }

  extension View {
    public func reviewPaper() -> some View {
      self
        .background(alignment: .top) {
          LinearGradient(
            colors: [LorvexDesign.Palette.Destination.review.opacity(0.065), .clear],
            startPoint: .top, endPoint: .bottom
          )
          .frame(height: 250).ignoresSafeArea(edges: .top)
        }
        .background(.background)
    }
  }

  public struct ReviewHeadingLabel: View {
    let title: String

    public init(_ title: String) { self.title = title }

    public var body: some View {
      Label {
        Text(title)
      } icon: {
        Image(systemName: "book.pages").foregroundStyle(LorvexDesign.Palette.Destination.review)
      }
      .font(LorvexDesign.Typography.primaryEmphasis)
      .foregroundStyle(.secondary)
    }
  }

  public struct ReviewHeading<Context: View>: View {
    let date: String
    let identifier: String
    let context: Context

    public init(date: String, identifier: String, @ViewBuilder context: () -> Context) {
      self.date = date
      self.identifier = identifier
      self.context = context()
    }

    public var body: some View {
      HStack(spacing: LorvexDesign.Spacing.s) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          context
          Text(date, serifVoice: .pageSentence)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(identifier)
        }
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
        Color.clear.frame(maxWidth: .infinity)
          .overlay { LorvexDayLandscape.night }
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }
#endif
