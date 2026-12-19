#if os(macOS) || os(iOS)
  import SwiftUI

  /// The user's text stays in the editor. The other copy is selectable and
  /// read-only. Neither choice writes to the store.
  public struct MemoryEditComparison: View {
    private let conflict: MemoryEditConflict
    private let keep: String
    private let choose: @MainActor (Bool) -> Void

    public init(_ conflict: MemoryEditConflict, keep: String, choose: @escaping @MainActor (Bool) -> Void) {
      self.conflict = conflict
      self.keep = keep
      self.choose = choose
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Label {
          Text(
            conflict.current == nil
              ? String(
                localized: "memory.review.gone",
                defaultValue: "The original was renamed or deleted. You can save your draft as a new memory.",
                table: "Localizable", bundle: CoreL10n.bundle)
              : String(
                localized: "memory.review.changed",
                defaultValue: "This memory changed. Here’s the saved text.",
                table: "Localizable", bundle: CoreL10n.bundle)
          )
          .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
        }
        .font(LorvexDesign.Typography.primaryEmphasis)
        .accessibilityIdentifier("memory.review.message")
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.l) { choices }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) { choices }
        }
        .buttonStyle(.borderless)
        if let current = conflict.current { savedText(current) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func savedText(_ current: MemoryEntry) -> some View {
      Text(verbatim: current.content)
        .font(LorvexDesign.Typography.primaryText)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("memory.review.content")
    }

    @ViewBuilder private var choices: some View {
      if conflict.current != nil {
        Button {
          choose(true)
        } label: {
          Text(
            String(
              localized: "memory.review.load", defaultValue: "Use saved text",
              table: "Localizable", bundle: CoreL10n.bundle)
          )
          .fixedSize(horizontal: false, vertical: true)
          .frame(minHeight: actionHeight)
        }
        .accessibilityIdentifier("memory.review.load")
      }
      Button {
        choose(false)
      } label: {
        Text(keep)
          .fixedSize(horizontal: false, vertical: true)
          .frame(minHeight: actionHeight)
      }
      .accessibilityIdentifier("memory.review.keep")
    }

    private var actionHeight: CGFloat {
      #if os(macOS)
        28
      #else
        44
      #endif
    }
  }
#endif
