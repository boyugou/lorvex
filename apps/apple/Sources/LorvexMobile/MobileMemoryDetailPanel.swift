import LorvexCore
import SwiftUI

/// A memory entry's detail: its title, the note's text and when it was last
/// updated. Edit and Delete are in the navigation bar of a screen, or at the
/// end of a pane's header. Delete asks first. The panel fills the width it is
/// given: a split's detail pane as it is, and a pushed screen inset to the
/// enclosing screen's readable margin, which a scroll view only honors when it
/// applies the margin itself.
struct MobileMemoryDetailPanel: View {
  let entry: MemoryEntry
  let isSaving: Bool
  let edit: () -> Void
  /// Deletes the entry once the confirmation is accepted.
  let delete: () -> Void
  @Environment(\.mobileDetailPresentation) private var presentation
  @State private var isConfirmingDelete = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        header
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          content
          updatedCaption
            .padding(.horizontal, LorvexDesign.Spacing.l)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .mobileDetailPanelPadding()
    }
    .mobileReadableScrollMargins()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(LorvexDesign.Palette.groupedBackground)
    .mobileDetailScreenChrome(title: entry.displayTitle) {
      ToolbarItemGroup(placement: .primaryAction) {
        editAction
        moreActions
      }
    }
    .accessibilityIdentifier("mobileMemory.detailPanel")
  }

  private var header: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
      Text(userContent: entry.displayTitle)
        .font(LorvexDesign.Typography.detailTitle)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .mobileDetailHeadline()
        .accessibilityAddTraits(.isHeader)
      if presentation == .pane {
        Spacer(minLength: 0)
        MobileDetailPaneActions {
          editAction
          moreActions
        }
      }
    }
  }

  private var content: some View {
    Text(userContent: entry.content)
      .font(LorvexDesign.Typography.primaryText)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(LorvexDesign.Spacing.l)
      .background(
        LorvexDesign.Palette.card, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous))
  }

  /// When the note last changed, as a caption under its text: secondary
  /// information, so it takes no card of its own.
  private var updatedCaption: some View {
    Text(
      String(
        format: String(
          localized: "memory.detail.updated_at", defaultValue: "Updated %@", table: "Localizable",
          bundle: MobileL10n.bundle),
        formattedUpdatedAt)
    )
    .font(LorvexDesign.Typography.tertiaryText)
    .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    .monospacedDigit()
  }

  /// `updatedAt` is the canonical `SyncTimestamp` — always millisecond form
  /// (`…SS.mmmZ`), so it must be parsed with the fractional-seconds formatter
  /// (`iso8601` without `.withFractionalSeconds` returns nil and would silently
  /// fall back to the raw string). Rendered as a readable local date/time.
  private var formattedUpdatedAt: String {
    LorvexDateFormatters.iso8601Fractional.date(from: entry.updatedAt)
      .map { LorvexDateFormatters.dayAndClockTime($0) } ?? entry.updatedAt
  }

  private var editAction: some View {
    Button(
      String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle),
      action: edit
    )
    .disabled(isSaving)
    .accessibilityIdentifier("mobileMemory.detail.edit")
  }

  private var moreActions: some View {
    Menu {
      Button(role: .destructive) {
        isConfirmingDelete = true
      } label: {
        Label(
          String(
            localized: "common.delete", defaultValue: "Delete", table: "Localizable",
            bundle: MobileL10n.bundle), systemImage: "trash")
      }
      .accessibilityIdentifier("mobileMemory.detail.delete")
    } label: {
      Label(
        String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: MobileL10n.bundle),
        systemImage: "ellipsis")
    }
    .disabled(isSaving)
    .accessibilityIdentifier("mobileMemory.detail.more")
    .mobileDeleteConfirmation(
      isPresented: $isConfirmingDelete,
      title: MobileMemoryDeleteCopy.title(for: entry),
      message: MobileMemoryDeleteCopy.message,
      delete: delete
    )
  }
}
