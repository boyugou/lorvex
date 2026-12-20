import LorvexCore
import SwiftUI

/// The same time-scale control in Calendar and Review. Keep the window's
/// native toolbar item, its focus target and the segmented picker for AX.
struct WorkspaceModeControl<Mode: Hashable>: View {
  @Binding var selection: Mode
  let options: [Mode]
  let label: String
  let title: (Mode) -> String
  @Environment(\.layoutDirection) private var layoutDirection
  @FocusState private var hasKeyboardFocus: Bool

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.xxs) {
      ForEach(options, id: \.self) { option in
        Button {
          selection = option
          hasKeyboardFocus = true
        } label: {
          // Size to the emphasized label even at rest. A new selection
          // cannot move another segment or shift the centered toolbar.
          Text(verbatim: title(option))
            .font(LorvexDesign.Typography.secondaryText)
            .fontWeight(.semibold)
            .hidden()
            .overlay {
              Text(verbatim: title(option))
                .font(LorvexDesign.Typography.secondaryText)
                .fontWeight(option == selection ? .semibold : .medium)
                .lineLimit(1)
            }
            .frame(minWidth: 30)
        }
        .buttonStyle(
          WorkspaceToolbarButtonStyle(selected: option == selection, horizontalPadding: LorvexDesign.Spacing.sm)
        )
        .focusable(false)
      }
    }
    .fixedSize()
    .padding(LorvexDesign.Spacing.xxs)
    .background(LorvexDesign.Palette.insetFill, in: Capsule())
    .focusable()
    .focused($hasKeyboardFocus)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard press.modifiers.intersection([.command, .control, .option, .shift]).isEmpty,
        let index = options.firstIndex(of: selection)
      else { return .ignored }
      let forward = (press.key == .rightArrow) == (layoutDirection == .leftToRight)
      let next = index + (forward ? 1 : -1)
      if options.indices.contains(next) { selection = options[next] }
      return .handled
    }
    .accessibilityRepresentation {
      Picker(label, selection: $selection) {
        ForEach(options, id: \.self) { option in
          Text(verbatim: title(option)).tag(option)
        }
      }
      .pickerStyle(.segmented)
    }
  }
}

/// An entry is a writing surface. A quiet edge marks where typing
/// starts. Only the field taking input gets the accent keyline.
private struct WorkspaceWritingSurface: ViewModifier {
  let focused: Bool
  let embedded: Bool
  @Environment(\.colorScheme) private var scheme
  @State private var hovering = false
  @Environment(\.colorSchemeContrast) private var contrast

  private var edge: Double {
    if contrast == .increased { return 0.62 }
    if hovering { return 0.32 }
    if embedded { return 0 }
    return scheme == .dark ? 0.22 : 0.15
  }

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
    content
      .background(embedded ? Color.clear : LorvexDesign.Palette.card, in: shape)
      .overlay {
        shape.strokeBorder(
          focused
            ? LorvexDesign.Palette.accent
            : Color.primary.opacity(edge),
          lineWidth: focused ? 1.5 : 1
        )
        .allowsHitTesting(false)
      }
      .onHover { hovering = $0 }
  }
}

extension View {
  func workspaceWritingSurface(focused: Bool, embedded: Bool = false) -> some View {
    modifier(WorkspaceWritingSurface(focused: focused, embedded: embedded))
  }
}

/// Task and list menus keep their title and footprint when a filter changes.
/// Let the native toolbar draw one surface for the menu, including hover.
struct WorkspaceViewOptionsMenu<Content: View>: View {
  let title: String
  let symbol: String
  let active: Bool
  @ViewBuilder let content: () -> Content

  var body: some View {
    Menu(content: content) {
      HStack(spacing: LorvexDesign.Spacing.sm) {
        Image(systemName: symbol)
          .frame(width: 16)
          .foregroundStyle(active ? LorvexDesign.Palette.accent : Color.primary)
        Text(verbatim: title).lineLimit(1)
        Image(systemName: "chevron.down")
          .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
          .imageScale(.small)
          .foregroundStyle(.secondary)
      }
      .font(LorvexDesign.Typography.primaryEmphasis)
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .frame(minHeight: 26)
      .contentShape(Capsule())
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
  }
}

/// Workspace controls share a hit target and show their background on interaction.
struct WorkspaceToolbarButtonStyle: ButtonStyle {
  var selected = false
  var horizontalPadding = LorvexDesign.Spacing.s

  func makeBody(configuration: Configuration) -> some View {
    Surface(configuration: configuration, selected: selected, horizontalPadding: horizontalPadding)
  }

  private struct Surface: View {
    let configuration: ButtonStyle.Configuration
    let selected: Bool
    let horizontalPadding: CGFloat
    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      configuration.label
        .fontWeight(.medium)
        .foregroundStyle(selected || hovering ? Color.primary : Color.primary.opacity(0.72))
        .opacity(isEnabled ? 1 : 0.5)
        .padding(.horizontal, horizontalPadding)
        .frame(minHeight: 26)
        .background {
          Capsule().fill(selected ? LorvexDesign.Palette.selectionFill : .clear)
          Capsule().fill(.primary.opacity(configuration.isPressed ? 0.12 : hovering ? 0.06 : 0))
        }
        .overlay {
          if selected && contrast == .increased {
            Capsule().strokeBorder(.primary)
          }
        }
        .contentShape(Capsule())
        .onHover { hovering = $0 }
    }
  }
}
