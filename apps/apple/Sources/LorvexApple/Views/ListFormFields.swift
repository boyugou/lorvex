import LorvexCore
import SwiftUI

/// The top of the create and edit list sheets: the list's icon tile and name
/// (``CreationSheetHeader``), with its description typed on the lines under
/// the name. A list has no other fields, so this header is the whole form.
struct ListSheetHeader: View {
  @Bindable var draft: ListDraft
  let idPrefix: String

  var body: some View {
    CreationSheetHeader(
      icon: $draft.icon,
      color: $draft.color,
      name: $draft.name,
      defaultIcon: "folder",
      namePrompt: String(
        localized: "lists.sheet.field.name_prompt", defaultValue: "List name", table: "Localizable",
        bundle: LorvexL10n.bundle),
      nameAccessibilityLabel: String(
        localized: "lists.sheet.field.name_a11y", defaultValue: "List name", table: "Localizable",
        bundle: LorvexL10n.bundle),
      idPrefix: idPrefix
    ) {
      TextField(
        String(
          localized: "lists.sheet.field.description_prompt", defaultValue: "Add a description",
          table: "Localizable", bundle: LorvexL10n.bundle),
        text: $draft.description,
        axis: .vertical
      )
      .lineLimit(1...3)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.secondary)
      .textFieldStyle(.plain)
      .accessibilityLabel(
        String(
          localized: "lists.sheet.field.description_a11y", defaultValue: "List description",
          table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .accessibilityIdentifier("\(idPrefix).description")
    }
  }
}

extension View {
  /// Presents the sheet for `draft`: Edit List when it holds an existing list,
  /// New List otherwise. Setting the binding to a draft opens the sheet, and
  /// the sheet clears it when it closes.
  func listSheet(_ draft: Binding<ListDraft?>, store: AppStore) -> some View {
    sheet(item: draft) { item in
      let isPresented = Binding(
        get: { draft.wrappedValue != nil },
        set: { if !$0 { draft.wrappedValue = nil } })
      if item.editedList != nil {
        EditListSheet(store: store, draft: item, isPresented: isPresented)
      } else {
        CreateListSheet(store: store, draft: item, isPresented: isPresented)
      }
    }
  }
}
