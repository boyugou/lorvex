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
        .buttonStyle(WorkspaceToolbarButtonStyle(selected: option == selection))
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
  @State private var hovering = false
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
    content
      .background(focused ? LorvexDesign.Palette.card : LorvexDesign.Palette.insetFill, in: shape)
      .overlay {
        shape.strokeBorder(
          focused
            ? LorvexDesign.Palette.accent
            : Color.primary.opacity(
              contrast == .increased ? 0.54 : hovering ? 0.22 : 0),
          lineWidth: focused ? 1.5 : 1
        )
        .allowsHitTesting(false)
      }
      .onHover { hovering = $0 }
  }
}

extension View {
  func workspaceWritingSurface(focused: Bool) -> some View {
    modifier(WorkspaceWritingSurface(focused: focused))
  }
}

/// Workspace controls share a hit target and show their background on interaction.
struct WorkspaceToolbarButtonStyle: ButtonStyle {
  var selected = false

  func makeBody(configuration: Configuration) -> some View {
    Surface(configuration: configuration, selected: selected)
  }

  private struct Surface: View {
    let configuration: ButtonStyle.Configuration
    let selected: Bool
    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      configuration.label
        .fontWeight(.medium)
        .foregroundStyle(selected || hovering ? Color.primary : Color.primary.opacity(0.72))
        .opacity(isEnabled ? 1 : 0.5)
        .padding(.horizontal, LorvexDesign.Spacing.s)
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
