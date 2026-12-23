import LorvexCore
import SwiftUI

private enum ListCatalogRowMetrics {
  static let iconSize: CGFloat = 24
  static let iconFontSize: CGFloat = 15
  static let cornerRadius: CGFloat = 7
  static let horizontalPadding: CGFloat = LorvexDesign.Spacing.s
  static let verticalPadding: CGFloat = LorvexDesign.Spacing.s
}

/// One list in the Lists catalog: its icon and name, its open tasks counted at
/// the trailing edge, as the sidebar and the iPhone count them, and its
/// description. Under it stand its first open tasks in the canonical order and
/// a count of the rest, so the catalog shows what each list holds next.
/// Clicking the row opens the list; clicking a task opens it there, and its
/// circle completes it. The pointer brings up a menu with the list commands.
/// The Inbox can be edited, but cannot be archived or deleted.
struct ListCatalogRow: View {
  let list: LorvexList
  /// The list's first open tasks; empty shows the list alone.
  var previewTasks: [LorvexTask] = []
  var openTask: (LorvexTask.ID) -> Void = { _ in }
  var completeTask: (LorvexTask.ID) -> Void = { _ in }
  let select: () -> Void
  let edit: () -> Void
  let delete: () -> Void
  let archive: () -> Void
  let canMoveUp: Bool
  let canMoveDown: Bool
  let moveUp: () -> Void
  let moveDown: () -> Void
  @State private var isShowingDeleteConfirmation = false
  @State private var isHovering = false
  @FocusState private var menuIsFocused: Bool
  @Environment(\.openWindow) private var openWindow

  private var tint: Color {
    Color(lorvexHex: list.color) ?? .accentColor
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      // Keep the full card clickable, including its padding. The menu and
      // task previews sit above this target and receive their own clicks.
      openList
      rowContent
        .padding(.horizontal, ListCatalogRowMetrics.horizontalPadding)
        .padding(.vertical, ListCatalogRowMetrics.verticalPadding)
    }
    .fixedSize(horizontal: false, vertical: true)
    .onHover { isHovering = $0 }
    .contextMenu { listCommands }
    .confirmationDialog(
      deleteDialogTitle,
      isPresented: $isShowingDeleteConfirmation,
      titleVisibility: .visible
    ) {
      // Empty lists delete outright; a list still holding tasks can't be
      // deleted (delete hard-blocks), so the forward action is to archive it.
      if list.totalCount == 0 {
        Button(
          String(
            localized: "list_row.delete.confirm", defaultValue: "Delete List", table: "Localizable",
            bundle: LorvexL10n.bundle), role: .destructive, action: delete)
        Button(
          String(
            localized: "list_row.delete.keep", defaultValue: "Keep", table: "Localizable", bundle: LorvexL10n.bundle),
          role: .cancel
        ) {}
      } else {
        Button(
          String(
            localized: "list_row.archive.confirm", defaultValue: "Archive List", table: "Localizable",
            bundle: LorvexL10n.bundle), action: archive)
        Button(
          String(
            localized: "list_row.delete.keep", defaultValue: "Keep", table: "Localizable", bundle: LorvexL10n.bundle),
          role: .cancel
        ) {}
      }
    } message: {
      Text(deleteDialogMessage)
    }
  }

  private var rowContent: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
        header
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        actionsMenu
          .focused($menuIsFocused)
          .opacity(isHovering || menuIsFocused ? 1 : 0)
        openCount
      }
      if !previewTasks.isEmpty {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(previewTasks) { task in
            ListCatalogPreviewTaskRow(
              task: task, open: { openTask(task.id) }, complete: { completeTask(task.id) })
          }
          if list.openCount > previewTasks.count {
            Text(moreText(list.openCount - previewTasks.count))
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)
              .padding(.vertical, LorvexDesign.Spacing.xxs)
              .padding(.leading, ListCatalogPreviewTaskRow.titleInset)
              .allowsHitTesting(false)
          }
        }
        // Under the name, past the icon column.
        .padding(.leading, ListCatalogRowMetrics.iconSize + LorvexDesign.Spacing.m)
      }
    }
  }

  private func moreText(_ count: Int) -> String {
    String(
      localized: "list_row.more_open", defaultValue: "\(count) more open", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  private var header: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      LorvexListIconView(
        icon: list.icon,
        tint: tint,
        size: ListCatalogRowMetrics.iconSize,
        font: .system(size: ListCatalogRowMetrics.iconFontSize, weight: .medium))

      VStack(alignment: .leading, spacing: 0) {
        Text(list.displayName)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .foregroundStyle(.primary)
          .lineLimit(1)
          .frame(minHeight: ListCatalogRowMetrics.iconSize)

        if let description = list.description, !description.isEmpty {
          Text(userContent: description)
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .lineLimit(1)
        }
      }

      Spacer(minLength: LorvexDesign.Spacing.m)
    }
  }

  @ViewBuilder
  private var openCount: some View {
    if list.openCount > 0 {
      Text(list.openCount, format: .number)
        .font(LorvexDesign.Typography.secondaryText.monospacedDigit())
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .frame(minHeight: ListCatalogRowMetrics.iconSize)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  private var rowBackground: AnyShapeStyle {
    isHovering ? AnyShapeStyle(LorvexDesign.Palette.hoverFill) : AnyShapeStyle(Color.clear)
  }

  private var openList: some View {
    RoundedRectangle(cornerRadius: ListCatalogRowMetrics.cornerRadius, style: .continuous)
      .fill(rowBackground)
      .contentShape(Rectangle())
      .onTapGesture(perform: select)
      .lorvexKeyboardActivation(select)
      .help(
        String(
          localized: "list_row.open_scope.help", defaultValue: "Open Tasks in This List", table: "Localizable",
          bundle: LorvexL10n.bundle)
      )
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(list.spokenSummary)
      .accessibilityHint(list.description ?? "")
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { select() }
      .accessibilityActions {
        Button(
          String(
            localized: "list_row.edit.action", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle),
          action: edit)
        if !list.isInbox {
          Button(
            String(
              localized: "list_row.archive.action", defaultValue: "Archive List", table: "Localizable",
              bundle: LorvexL10n.bundle), action: archive)
          Button(
            String(
              localized: "list_row.delete.action", defaultValue: "Delete", table: "Localizable",
              bundle: LorvexL10n.bundle)
          ) {
            isShowingDeleteConfirmation = true
          }
        }
        // The menu is drawn only under the pointer, so VoiceOver finds the
        // rest of its commands here.
        Button(
          String(
            localized: "list_row.open_new_window", defaultValue: "Open in New Window", table: "Localizable",
            bundle: LorvexL10n.bundle)
        ) { openWindow(value: list.id) }
        if canMoveUp {
          Button(
            String(
              localized: "list_row.move_up", defaultValue: "Move Up", table: "Localizable", bundle: LorvexL10n.bundle),
            action: moveUp)
        }
        if canMoveDown {
          Button(
            String(
              localized: "list_row.move_down", defaultValue: "Move Down", table: "Localizable",
              bundle: LorvexL10n.bundle), action: moveDown)
        }
      }
      .accessibilityIdentifier("list.row.\(list.id)")
  }

  private var actionsMenu: some View {
    Menu {
      listCommands
    } label: {
      Image(systemName: "ellipsis")
        .font(LorvexDesign.Typography.primaryEmphasis)
        .foregroundStyle(.secondary)
        .frame(width: 28, height: 24)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: LorvexL10n.bundle))
    .accessibilityLabel(
      String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .accessibilityValue(Text(verbatim: list.displayName))
    .accessibilityIdentifier("list.actions.\(list.id)")
  }

  @ViewBuilder
  private var listCommands: some View {
    Button(
      String(localized: "list_row.edit.action", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "pencil", action: edit
    )
    .help(
      String(
        localized: "list_row.edit.help", defaultValue: "Edit list", table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .accessibilityLabel(
      String(
        format: String(
          localized: "list_row.edit.a11y", defaultValue: "Edit %@", table: "Localizable", bundle: LorvexL10n.bundle),
        list.displayName)
    )
    .accessibilityIdentifier("list.action.edit")
    Button(
      String(
        localized: "list_row.open_new_window", defaultValue: "Open in New Window", table: "Localizable",
        bundle: LorvexL10n.bundle), systemImage: "macwindow.on.rectangle"
    ) {
      openWindow(value: list.id)
    }
    Divider()
    Button(
      String(localized: "list_row.move_up", defaultValue: "Move Up", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "chevron.up"
    ) {
      moveUp()
    }
    .disabled(!canMoveUp)

    Button(
      String(
        localized: "list_row.move_down", defaultValue: "Move Down", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "chevron.down"
    ) {
      moveDown()
    }
    .disabled(!canMoveDown)
    if !list.isInbox {
      Divider()
      Button(
        String(
          localized: "list_row.archive.action", defaultValue: "Archive List", table: "Localizable",
          bundle: LorvexL10n.bundle), systemImage: "archivebox", action: archive)
      Button(
        String(
          localized: "list_row.delete.action", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle),
        systemImage: "trash", role: .destructive
      ) {
        isShowingDeleteConfirmation = true
      }
      .help(
        String(
          localized: "list_row.delete.help", defaultValue: "Delete list", table: "Localizable",
          bundle: LorvexL10n.bundle)
      )
      .accessibilityLabel(
        String(
          format: String(
            localized: "list_row.delete.a11y", defaultValue: "Delete %@", table: "Localizable",
            bundle: LorvexL10n.bundle), list.displayName)
      )
      .accessibilityIdentifier("list.action.delete")
    }
  }

  private var deleteDialogTitle: String {
    if list.totalCount == 0 {
      return String(
        format: String(
          localized: "list_row.delete.title", defaultValue: "Delete list “%@”?", table: "Localizable",
          bundle: LorvexL10n.bundle),
        list.displayName
      )
    }
    return String(
      format: String(
        localized: "list_row.archive.title", defaultValue: "Archive list “%@”?", table: "Localizable",
        bundle: LorvexL10n.bundle),
      list.displayName
    )
  }

  private var deleteDialogMessage: String {
    if list.totalCount == 0 {
      return String(
        localized: "list_row.delete.empty_message",
        defaultValue: "The list is empty and will be removed.",
        table: "Localizable",
        bundle: LorvexL10n.bundle
      )
    }
    return String(
      localized: "list_row.archive.nonempty_count_message",
      defaultValue:
        "“\(list.displayName)” can’t be deleted while it still holds \(list.totalCount) tasks. Archive it instead to retire it while keeping its tasks and history. You can unarchive it later.",
      table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
}
