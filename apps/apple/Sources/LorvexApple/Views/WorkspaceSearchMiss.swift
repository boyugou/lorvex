import LorvexCore
import SwiftUI

/// A completed search with no matches. The workspace owns both the
/// field and its scope, including in a detached journal window.
struct WorkspaceSearchMiss: View {
  let query: String
  var broaden: LorvexEmptyStateAction?
  var clearIdentifier = "search.empty.clear"
  let clear: () -> Void

  var title: String {
    // Bound the display cost of a paste without changing the actual search.
    let line = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let excerpt = line.count > 64 ? "\(line.prefix(40))…\(line.suffix(20))" : line
    return String(
      format: String(
        localized: "common.search.empty_title", defaultValue: "No Results for “%@”",
        table: "Localizable", bundle: LorvexL10n.bundle),
      excerpt)
  }

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.l) {
      SearchIllustration()
      VStack(spacing: LorvexDesign.Spacing.s) {
        Text(title, serifVoice: .pageSentence)
          .lineLimit(2)
          .truncationMode(.middle)
          .accessibilityAddTraits(.isHeader)
        if broaden == nil {
          Text(
            String(
              localized: "common.search.empty_message",
              defaultValue: "Check the spelling or try a different search.",
              table: "Localizable", bundle: LorvexL10n.bundle)
          )
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      if let broaden {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.m) { actions(broaden) }
          VStack(spacing: LorvexDesign.Spacing.s) { actions(broaden) }
        }
      } else {
        clearButton
          .buttonStyle(.bordered)
          .buttonBorderShape(.capsule)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: 480)
    .padding(LorvexDesign.Spacing.l)
    .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("lorvex.emptyState.panel")
  }

  @ViewBuilder private func actions(_ broaden: LorvexEmptyStateAction) -> some View {
    Button(action: broaden.handler) {
      Label(broaden.title, systemImage: broaden.systemImage)
    }
    .buttonStyle(LorvexWorkButtonStyle())
    .accessibilityIdentifier("search.empty.broaden")
    clearButton.buttonStyle(.link)
  }

  private var clearButton: some View {
    Button(action: clear) {
      Text(
        String(
          localized: "common.clear_search", defaultValue: "Clear Search",
          table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .frame(minHeight: 28)
      .contentShape(Capsule())
    }
    .controlSize(.regular)
    .accessibilityIdentifier(clearIdentifier)
  }
}

/// Look through the lines of a list to the landscape from Today.
private struct SearchIllustration: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let ink = scheme == .dark ? LorvexDesign.Palette.Sky.mist : LorvexDesign.Palette.Sky.ridge
    ZStack {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        ForEach([78, 96, 64], id: \.self) { width in
          HStack(spacing: LorvexDesign.Spacing.sm) {
            Circle().frame(width: 4, height: 4)
            Capsule().frame(width: CGFloat(width), height: 3)
          }
        }
      }
      .foregroundStyle(ink.opacity(0.24))
      Capsule().fill(ink)
        .frame(width: 6, height: 26)
        .rotationEffect(.degrees(-45))
        .offset(x: 24, y: 24)
      LorvexDayLandscape(minutes: 720)
        .frame(width: 100, height: 40)
        .frame(width: 46, height: 46)
        .background(LorvexDesign.Palette.card)
        .clipShape(Circle())
        .overlay(Circle().stroke(ink, lineWidth: 3))
    }
    .frame(height: 58)
    .padding(.bottom, LorvexDesign.Spacing.s)
    .accessibilityHidden(true)
  }
}
