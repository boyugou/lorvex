import LorvexCore
import SwiftUI

struct DraftSheetHeader: View {
  let title: String
  let subtitle: String
  let systemImage: String

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
      Image(systemName: systemImage)
        .font(LorvexDesign.Typography.primaryEmphasis)
        .foregroundStyle(.tint)
        .frame(width: 28, height: 28)
        .background(.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(title)
          .font(LorvexDesign.Typography.primaryEmphasis)
        Text(subtitle)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
      }
    }
  }
}

struct DraftSheetPanel<Content: View>: View {
  let accessibilityIdentifier: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      content()
    }
    .lorvexInsetPanel()
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}

struct DraftSheetField<Content: View>: View {
  let title: String
  let systemImage: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Label(title, systemImage: systemImage)
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .foregroundStyle(.secondary)
      content()
        .lorvexInsetPanel(padding: LorvexDesign.Spacing.s)
    }
  }
}

/// A form row that opens a menu: the field's name leading, its value and the
/// menu indicator trailing. The whole row opens the menu, including the name
/// and the space between it and the value. The menu owns keyboard navigation.
struct DraftSheetMenuRow<Items: View>: View {
  let title: String
  let value: String
  var dot: Color?
  @ViewBuilder let items: () -> Items

  var body: some View {
    Menu(content: items) {
      LabeledContent(title) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.sm) {
          if let dot {
            Image(systemName: "circle.fill")
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(dot)
          }
          Text(verbatim: value)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .multilineTextAlignment(.trailing)
          Image(systemName: "chevron.up.chevron.down")
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
        }
      }
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .accessibilityLabel(title)
    .accessibilityValue(value)
  }
}

/// The trailing Cancel / confirm button row shared by the draft sheets. Carries
/// the Escape (`.cancelAction`) and Return (`.defaultAction`) shortcuts and the
/// `<idPrefix>.cancel` / `<idPrefix>.confirm` accessibility identifiers, so each
/// sheet supplies only its confirm title, accessibility label, action, and the
/// confirm-disabled predicate. A sheet that can also delete what it edits puts
/// that button in `leading`, across the row from the two answers, and one whose
/// save can take seconds shows a spinner beside them while `isSubmitting`.
///
/// Cancel and Escape close a sheet at once unless it `holdsWriting`, words the
/// person typed and has not saved; then they ask first.
struct DraftSheetFooter<Leading: View>: View {
  let idPrefix: String
  let confirmTitle: String
  let confirmAccessibilityLabel: String
  /// The confirm button's tooltip, such as why it is unavailable.
  var confirmHelp = ""
  let isConfirmDisabled: Bool
  var isSubmitting = false
  let holdsWriting: Bool
  let cancel: () -> Void
  let confirm: () -> Void
  @ViewBuilder let leading: () -> Leading
  @State private var confirmsDiscard = false

  var body: some View {
    HStack {
      leading()
      Spacer()
      if isSubmitting {
        ProgressView().controlSize(.small)
      }
      Button(
        String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle)
      ) {
        if holdsWriting { confirmsDiscard = true } else { cancel() }
      }
      .accessibilityLabel(
        String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .accessibilityIdentifier("\(idPrefix).cancel")
      .keyboardShortcut(.cancelAction)
      .alert(
        String(
          localized: "memory.composer.discard_title", defaultValue: "Discard unsaved changes?", table: "Localizable",
          bundle: LorvexL10n.bundle),
        isPresented: $confirmsDiscard
      ) {
        Button(
          String(
            localized: "memory.composer.discard", defaultValue: "Discard", table: "Localizable",
            bundle: LorvexL10n.bundle),
          role: .destructive, action: cancel)
        Button(
          String(
            localized: "common.keep_editing", defaultValue: "Keep Editing", table: "Localizable",
            bundle: LorvexL10n.bundle),
          role: .cancel
        ) {}
      }
      Button(confirmTitle, action: confirm)
        .accessibilityLabel(confirmAccessibilityLabel)
        .accessibilityIdentifier("\(idPrefix).confirm")
        .keyboardShortcut(.defaultAction)
        .disabled(isConfirmDisabled)
        .help(confirmHelp)
    }
  }
}

extension DraftSheetFooter where Leading == EmptyView {
  init(
    idPrefix: String, confirmTitle: String, confirmAccessibilityLabel: String, isConfirmDisabled: Bool,
    holdsWriting: Bool, cancel: @escaping () -> Void, confirm: @escaping () -> Void
  ) {
    self.init(
      idPrefix: idPrefix, confirmTitle: confirmTitle, confirmAccessibilityLabel: confirmAccessibilityLabel,
      isConfirmDisabled: isConfirmDisabled, holdsWriting: holdsWriting, cancel: cancel, confirm: confirm,
      leading: { EmptyView() })
  }
}

/// The layout a create or edit sheet shares: a small centered `title` naming
/// the action ("New List", "Edit Event"), the thing being made below it
/// (``CreationSheetHeader``, ``CalendarEventSheetHeader``), its remaining fields as grouped form sections
/// (labels leading, controls trailing, explanations in section footers), and
/// the Cancel / confirm row. The form scrolls inside the sheet when its
/// sections outgrow the sheet's height. A sheet whose header holds every
/// field (``init(header:footer:)``) has no form: the header sits directly
/// above the buttons and the sheet hugs its content.
struct CreationSheetLayout<Header: View, Sections: View, Footer: View>: View {
  let title: String
  var height: CGFloat? = 560
  @ViewBuilder let header: () -> Header
  @ViewBuilder let sections: () -> Sections
  @ViewBuilder let footer: () -> Footer

  var body: some View {
    VStack(spacing: 0) {
      Text(title)
        .font(LorvexDesign.Typography.primaryEmphasis)
        .frame(maxWidth: .infinity)
        .padding(.top, LorvexDesign.Spacing.m)
        .accessibilityAddTraits(.isHeader)
      header()
        .padding(.horizontal, LorvexDesign.Spacing.l)
        .padding(.top, LorvexDesign.Spacing.m)
        .padding(.bottom, Sections.self == EmptyView.self ? LorvexDesign.Spacing.l : LorvexDesign.Spacing.xs)
      if Sections.self != EmptyView.self {
        Form {
          sections()
        }
        .formStyle(.grouped)
      }
      footer()
        .padding(.horizontal, LorvexDesign.Spacing.l)
        .padding(.top, Sections.self == EmptyView.self ? 0 : LorvexDesign.Spacing.s)
        .padding(.bottom, LorvexDesign.Spacing.l)
    }
    .frame(width: 460, height: height)
  }
}

extension CreationSheetLayout where Sections == EmptyView {
  init(
    title: String, @ViewBuilder header: @escaping () -> Header, @ViewBuilder footer: @escaping () -> Footer
  ) {
    self.init(title: title, height: nil, header: header, sections: { EmptyView() }, footer: footer)
  }
}
