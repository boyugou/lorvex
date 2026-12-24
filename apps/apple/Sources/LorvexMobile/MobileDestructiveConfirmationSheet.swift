import LorvexCore
import SwiftUI

/// Keep the scope, consequences and action in reading order, even when larger
/// text pushes the confirmation below the fold.
struct MobileDestructiveConfirmationSheet: View {
  let systemImage: String
  let title: String
  let message: String
  let confirmTitle: String
  let accessibilityIdentifierPrefix: String
  let onConfirm: () -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        Image(systemName: systemImage)
          .font(.largeTitle.weight(.medium))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Text(title)
          .font(.title2.bold())
          .multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
          .padding(.top, LorvexDesign.Spacing.m)
        Text(message)
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, LorvexDesign.Spacing.s)
        Button(role: .destructive) {
          dismiss()
          onConfirm()
        } label: {
          Text(confirmTitle)
            .font(LorvexDesign.Typography.sectionHeader)
            .frame(maxWidth: .infinity, minHeight: 28)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(LorvexDesign.Palette.error)
        .accessibilityIdentifier("\(accessibilityIdentifierPrefix).confirm")
        .padding(.top, LorvexDesign.Spacing.l)
        Button(role: .cancel) {
          dismiss()
        } label: {
          Text(
            String(
              localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
              bundle: MobileL10n.bundle)
          )
          .font(LorvexDesign.Typography.sectionHeader)
          .frame(maxWidth: .infinity, minHeight: 48)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("\(accessibilityIdentifierPrefix).cancel")
        .padding(.top, LorvexDesign.Spacing.xs)
      }
      .frame(maxWidth: 460)
      .padding(.horizontal, LorvexDesign.Spacing.l)
      .padding(.top, LorvexDesign.Spacing.l)
      .padding(.bottom, LorvexDesign.Spacing.s)
      .frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .scrollBounceBehavior(.basedOnSize)
    .presentationBackground(.background)
    .mobileSystemContentMargins()
    .presentationDragIndicator(.visible)
    .presentationDetents(dynamicTypeSize > .large ? [.large] : [.medium, .large])
  }
}

/// While a confirmed erase runs, the row is a status, with space for the
/// spinner in the same leading column as the destructive action's icon.
struct MobileErasureProgress: View {
  let message: String

  var body: some View {
    Label {
      Text(message).fixedSize(horizontal: false, vertical: true)
    } icon: {
      ProgressView().controlSize(.small)
    }
    .foregroundStyle(.primary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(message)
  }
}
