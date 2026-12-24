import LorvexCore
import SwiftUI

/// How a detail view is presented: as a screen of its own on the navigation
/// stack, or as the detail pane of a list+detail split, beside the list that
/// chose it.
///
/// A screen owns the navigation bar, so it names itself there and keeps its
/// actions in the toolbar. A pane shares the one bar with the list beside it:
/// the bar keeps the list's title and toolbar, and the pane shows its actions
/// in its own content.
enum MobileDetailPresentation: Sendable {
  case screen
  case pane
}

extension EnvironmentValues {
  /// The presentation of the enclosing detail view: `.screen` unless a
  /// list+detail split placed it in its detail pane.
  @Entry var mobileDetailPresentation: MobileDetailPresentation = .screen
  /// Where a detail screen's headline reports its height.
  @Entry fileprivate var mobileDetailHeadlineHeight: Binding<CGFloat>?
}

extension View {
  /// The navigation title and toolbar items a detail view contributes when it
  /// is a screen of its own. The page opens with its own headline, so the bar
  /// names it only once that has scrolled away. In a split's detail pane they
  /// are left off, so the bar keeps the list's title and toolbar, and the pane
  /// shows its actions in its content instead.
  func mobileDetailScreenChrome<Items: ToolbarContent>(
    title: String, @ToolbarContentBuilder toolbar: () -> Items
  ) -> some View {
    modifier(MobileDetailScreenChrome(title: title, items: toolbar()))
  }

  /// Marks the page's own title, however many lines it takes: the navigation
  /// bar repeats it once it has scrolled away.
  func mobileDetailHeadline() -> some View { modifier(MobileDetailHeadline()) }
}

private struct MobileDetailHeadline: ViewModifier {
  @Environment(\.mobileDetailHeadlineHeight) private var height

  func body(content: Content) -> some View {
    content.onGeometryChange(for: CGFloat.self) {
      $0.size.height
    } action: {
      height?.wrappedValue = $0
    }
  }
}

private struct MobileDetailScreenChrome<Items: ToolbarContent>: ViewModifier {
  let title: String
  let items: Items
  @State private var isPastHeadline = false
  @Environment(\.mobileDetailPresentation) private var presentation
  @State private var headlineHeight: CGFloat = 28

  func body(content: Content) -> some View {
    switch presentation {
    case .screen:
      let headlineEnd = headlineHeight + LorvexDesign.Spacing.m
      content
        .environment(\.mobileDetailHeadlineHeight, $headlineHeight)
        .onScrollGeometryChange(for: Bool.self) { page in
          page.contentOffset.y + page.contentInsets.top > headlineEnd
        } action: { _, isPast in
          isPastHeadline = isPast
        }
        // Removing the toolbar item can leave a short title visible after a push.
        .navigationTitle(isPastHeadline ? title : "")
        .toolbarTitleDisplayMode(.inline)
        .toolbar { items }
    case .pane:
      content
    }
  }
}

/// A detail view's actions at the end of its header, where it is a pane and
/// has no navigation bar of its own.
struct MobileDetailPaneActions<Actions: View>: View {
  @ViewBuilder let actions: () -> Actions

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.s, content: actions)
      .labelStyle(PaneActionLabelStyle())
      .menuStyle(.button)
      .buttonStyle(PaneActionButtonStyle())
  }
}

/// The capsule of a task's Defer and Someday. The system's gray one looks like the selected row of the
/// list beside the pane.
private struct PaneActionButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
      .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .frame(minWidth: 44, minHeight: 44)
      .background(LorvexDesign.Palette.card, in: Capsule())
      .contentShape(Capsule())
      .opacity(configuration.isPressed ? 0.55 : 1)
      .reduceMotionAnimation(LorvexDesign.Motion.fade, value: configuration.isPressed)
  }
}

/// A symbol as tall as the word in the button beside it. An ellipsis alone is
/// a few points tall, and its button was 15 pt lower than Edit.
private struct PaneActionLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    Text(verbatim: "M")
      .hidden()
      .overlay { configuration.icon.fixedSize() }
      .frame(minWidth: 20)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel { _ in configuration.title }
  }
}
