import AppKit
import LorvexCore
import LorvexMarkdownUI
import SwiftUI

/// One memory entry as a native macOS list row: the entry's title
/// (``MemoryEntry/displayTitle``), the remembered content, and a last-updated
/// date. It carries no leading glyph: every entry is the same kind of note,
/// so a glyph would repeat on each row what the page title already says. Edit
/// and Delete appear on hover and in the row's context menu, and the whole row
/// taps to edit. With the keyboard, the row takes a focus stop: Return or Space
/// edits it, and Delete starts the same removal the context menu does. Memory is
/// AI-managed context the assistant keeps about the user; the app edits it as the
/// AI actor. VoiceOver reads the title and excerpt as the row's label and the
/// day it was last updated as its value.
struct MemoryEntryRow: View {
  let entry: MemoryEntry
  var query = ""
  var isEditing = false
  let edit: () -> Void
  let delete: () -> Void

  @State private var isHovering = false

  var body: some View {
    let match = entry.contentMatch(for: query)
    let excerpt = match?.text ?? MarkdownNote(String(entry.content.prefix(4_096))).excerpt
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
      headerLine
      if !excerpt.isEmpty {
        (match.map { Text($0.attributedExcerpt) } ?? Text(userContent: excerpt))
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(.primary.opacity(0.78))
          .lineSpacing(LorvexDesign.Spacing.xxs)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
          .textSelection(.enabled)
      }
    }
    .padding(LorvexDesign.Spacing.m)
    .background {
      MemoryHoverLayer(isHovering: $isHovering) { hovering in
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.m)
          .fill(isEditing ? Color.accentColor.opacity(0.10) : Color.primary.opacity(hovering ? 0.045 : 0))
      }
    }
    .contentShape(Rectangle())
    .onTapGesture(perform: edit)
    .lorvexKeyboardActivation(edit)
    .lorvexDeleteKey(delete)
    .onHover { hovering in
      lorvexAnimated(LorvexDesign.Motion.fade) { isHovering = hovering }
      if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(excerpt.isEmpty ? entry.displayTitle : "\(entry.displayTitle). \(excerpt)")
    .accessibilityValue(spokenUpdatedDay)
    // After the combine, so the tooltip is the one help text of the row; above
    // it every text in the row would carry its own copy and the row would read
    // "Edit, Edit, Edit".
    .help(String(localized: "memory.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle))
    .accessibilityAddTraits(.isButton)
    .accessibilityAddTraits(isEditing ? .isSelected : [])
    .accessibilityIdentifier("memory.row.\(entry.key)")
    .accessibilityAction { edit() }
    .accessibilityAction(
      named: Text(
        String(localized: "memory.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle)),
      edit
    )
    .contextMenu { contextMenu }
  }

  private var headerLine: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Text(userContent: entry.displayTitle)
        .font(LorvexDesign.Typography.sectionHeader)
        .lineLimit(2)
      Spacer(minLength: LorvexDesign.Spacing.s)
      let date = spokenUpdatedDay
      MemoryHoverLayer(isHovering: $isHovering) { isHovering in
        Text(date)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .frame(minWidth: 52, minHeight: 20, alignment: .trailing)
          .opacity(isHovering ? 0 : 1)
          .overlay(alignment: .trailing) {
            if isHovering { hoverActions }
          }
      }
    }
  }

  private var hoverActions: some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      Button(action: edit) {
        Image(systemName: "pencil").frame(width: 16, height: 16).contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .help(String(localized: "memory.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle))
      .accessibilityLabel(
        String(localized: "memory.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .accessibilityIdentifier("memory.row.edit.\(entry.key)")

      Button(role: .destructive, action: delete) {
        Image(systemName: "trash").frame(width: 16, height: 16).contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .help(String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle))
      .accessibilityLabel(
        String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .accessibilityIdentifier("memory.row.delete.\(entry.key)")
    }
  }

  @ViewBuilder
  private var contextMenu: some View {
    Button(
      String(localized: "memory.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "pencil",
      action: edit)
    Divider()
    Button(
      String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "trash",
      role: .destructive,
      action: delete)
  }

  /// The day the entry was last updated, as the row shows it.
  var spokenUpdatedDay: String { Self.formattedDay(entry.updatedAt) }

  /// A readable absolute day (e.g. "May 22, 2026") for the row. Memory
  /// timestamps arrive as ISO 8601 with or without fractional seconds (the MCP
  /// host writes `.000Z`-style values), so both forms parse; an unparseable
  /// string falls back to the raw text.
  private static func formattedDay(_ timestamp: String) -> String {
    guard
      let date = LorvexDateFormatters.iso8601Fractional.date(from: timestamp)
        ?? LorvexDateFormatters.iso8601.date(from: timestamp)
    else {
      return timestamp
    }
    return date.formatted(date: .abbreviated, time: .omitted)
  }
}

/// Moving between notes only updates the tint and the date slot. In
/// particular, it doesn't parse Markdown or search a long entry again.
private struct MemoryHoverLayer<Content: View>: View {
  @Binding var isHovering: Bool
  @ViewBuilder let content: (Bool) -> Content

  var body: some View { content(isHovering) }
}
