import LorvexCore
import SwiftUI

struct LorvexListIconView: View {
  enum Background {
    case none
    case roundedSquare(size: CGFloat, opacity: Double, cornerRadius: CGFloat)
  }

  let icon: String?
  let tint: Color
  let size: CGFloat
  let font: Font
  let background: Background
  let fixedEmojiSize: CGFloat?

  init(
    icon: String?,
    tint: Color,
    size: CGFloat,
    font: Font,
    fixedEmojiSize: CGFloat? = nil,
    background: Background = .none
  ) {
    self.icon = icon
    self.tint = tint
    self.size = size
    self.font = font
    self.background = background
    self.fixedEmojiSize = fixedEmojiSize
  }

  var body: some View {
    content
      .font(font)
      .frame(width: size, height: size)
      .background(backgroundView)
      .accessibilityHidden(true)
  }

  @ViewBuilder
  private var content: some View {
    if let systemImageName {
      Image(systemName: systemImageName)
        .foregroundStyle(tint)
    } else if let icon, !icon.isEmpty {
      if let fixedEmojiSize, icon.count == 1, icon.unicodeScalars.contains(where: { $0.properties.isEmoji }) {
        Text(verbatim: icon).font(.system(size: fixedEmojiSize)).fixedSize()
      } else {
        Text(icon)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
    } else {
      Image(systemName: "folder")
        .foregroundStyle(tint)
    }
  }

  @ViewBuilder
  private var backgroundView: some View {
    switch background {
    case .none:
      EmptyView()
    case .roundedSquare(let size, let opacity, let cornerRadius):
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .fill(tint.opacity(opacity))
        .frame(width: size, height: size)
    }
  }

  private var systemImageName: String? {
    Self.symbolName(for: icon)
  }

  /// The SF Symbol name a list icon names, or nil when the icon is an emoji or
  /// empty. List icons store either one; an all-ASCII value is a symbol name.
  nonisolated static func symbolName(for icon: String?) -> String? {
    guard let icon, !icon.isEmpty, icon.unicodeScalars.allSatisfy(\.isASCII) else {
      return nil
    }
    return icon
  }
}

/// A list as a menu item: its symbol beside its name, or its emoji before the
/// name, since a menu item draws only an image as its icon.
///
/// The symbol asks to stay visible. macOS 27 hides the symbol of a menu item
/// unless its label is styled `.titleAndIcon`, which is right for an action
/// and wrong for an item that names an object: without the style a list with
/// a symbol would lose its icon beside a list whose emoji stays.
struct LorvexListMenuLabel: View {
  let list: LorvexList

  var body: some View {
    if let symbol = LorvexListIconView.symbolName(for: list.icon) {
      Label(list.displayName, systemImage: symbol).labelStyle(.titleAndIcon)
    } else if let emoji = list.icon, !emoji.isEmpty {
      Text(verbatim: "\(emoji) \(list.displayName)")
    } else {
      Label(list.displayName, systemImage: "folder").labelStyle(.titleAndIcon)
    }
  }
}
