import LorvexCore
import SwiftUI

/// A batch belongs to one search. Text and selection change together, so
/// a hidden row cannot stay actionable until the next SwiftUI callback.
struct MobileCatalogSelection<ID: Hashable> {
  var text = "" {
    didSet {
      if text.trimmingCharacters(in: .whitespacesAndNewlines)
        != oldValue.trimmingCharacters(in: .whitespacesAndNewlines)
      {
        ids.removeAll()
      }
    }
  }
  var ids = Set<ID>()

  mutating func toggle(_ id: ID) {
    if !ids.insert(id).inserted { ids.remove(id) }
  }

  /// A sync or an edit can change the matches without changing the query.
  /// Resolve each action against those matches even before pruning runs.
  func selected<Row: Identifiable>(in matches: [Row]) -> [Row] where Row.ID == ID {
    matches.filter { ids.contains($0.id) }
  }
}

extension View {
  @ViewBuilder
  func mobileCatalogSearch(text: Binding<String>, prompt: String, isPresented: Binding<Bool>? = nil) -> some View {
    #if os(iOS)
      if #available(iOS 26, *) {
        catalogField(text, prompt, isPresented)
          // One behavior throughout: changing it while the field has the
          // keyboard rebuilds the field and drops the keyboard.
          .searchToolbarBehavior(.minimize)
      } else {
        catalogField(text, prompt, isPresented, placement: .navigationBarDrawer(displayMode: .always))
      }
    #else
      catalogField(text, prompt, isPresented)
    #endif
  }

  @ViewBuilder
  private func catalogField(
    _ text: Binding<String>, _ prompt: String, _ presented: Binding<Bool>?,
    placement: SearchFieldPlacement = .automatic
  ) -> some View {
    if let presented {
      searchable(text: text, isPresented: presented, placement: placement, prompt: prompt)
    } else {
      searchable(text: text, placement: placement, prompt: prompt)
    }
  }
}

/// Put the symbol above its label so “Complete” fits even in a four-action row.
struct MobileBatchLabel: View {
  let label: Text
  let systemImage: String
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  /// The height every icon is centered in, so the labels beneath share one
  /// baseline whatever each symbol's own height is.
  @ScaledMetric(relativeTo: .title3) private var iconHeight: CGFloat = 22

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.xxs) {
      if dynamicTypeSize < .xxLarge {
        Image(systemName: systemImage)
          .font(.title3)
          .frame(height: iconHeight)
          .accessibilityHidden(true)
      }
      label
        .font(.caption2.weight(.medium))
        .allowsTightening(true)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .frame(maxWidth: .infinity, minHeight: 44)
    .contentShape(Rectangle())
  }
}

/// For one item the dialog title already names it. For a batch, show a
/// bounded preview and the full count before deleting any history.
func mobileBatchDeleteMessage(_ warning: String, titles: [String], count: String) -> String {
  guard titles.count > 1 else { return warning }
  let preview = titles.prefix(3).map { title in
    title.count > 42 ? String(title.prefix(41)) + "…" : title
  }.formatted(.list(type: .and))
  return warning + "\n\n" + count + "\n" + preview + (titles.count > 3 ? "…" : "")
}

/// Bottom action bar for multi-select: a selected-count label, Clear, and a
/// destructive Delete that asks first, with a confirmation that points at its
/// button. The count string, delete label, confirmation copy, accessibility id,
/// and delete-enabled / busy flags vary per catalog; the layout is shared.
struct MobileBatchActionBar: View {
  let selectedCount: Int
  let countText: String
  let deleteLabel: String
  /// The question the delete confirmation asks.
  let confirmationTitle: String
  /// What a deletion means, under the question.
  let confirmationMessage: String?
  let canDelete: Bool
  let isBusy: Bool
  let accessibilityID: String
  let clear: () -> Void
  /// Deletes the selection once the confirmation is accepted.
  let delete: () -> Void

  @State private var isConfirmingDelete = false

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      Text(countText)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)

      Button(
        String(
          localized: "common.clear", defaultValue: "Clear", table: "Localizable",
          bundle: MobileL10n.bundle), action: clear
      )
      .disabled(selectedCount == 0 || isBusy)

      Button(role: .destructive) {
        isConfirmingDelete = true
      } label: {
        Label(deleteLabel, systemImage: "trash")
      }
      .disabled(!canDelete || isBusy)
      .mobileDeleteConfirmation(
        isPresented: $isConfirmingDelete,
        title: confirmationTitle,
        message: confirmationMessage,
        delete: delete
      )
    }
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .background(.bar)
    .accessibilityIdentifier(accessibilityID)
  }
}

/// The leading multi-select indicator for a catalog row: a filled circle when
/// selected, hollow when not, tinting to the accent color on selection. The
/// accessibility label is supplied by the caller so each catalog can name its
/// own item.
struct MobileBatchSelectionIndicator: View {
  let isSelected: Bool
  let accessibilityLabel: String
  /// Grows with the body style the glyph is set in, so the glyph stays in its
  /// column at every text size.
  @ScaledMetric(relativeTo: .body) private var width: CGFloat = 22

  var body: some View {
    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
      .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
      .frame(width: width)
      .accessibilityLabel(accessibilityLabel)
  }
}

/// A catalog row that grows a leading selection indicator in batch mode and
/// renders its content unchanged otherwise. Used by the Lists and Memory
/// catalogs, whose rows share this `HStack` shape.
struct MobileBatchSelectableRow<Content: View>: View {
  let isBatchSelecting: Bool
  let isSelected: Bool
  let selectionLabel: String
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      if isBatchSelecting {
        MobileBatchSelectionIndicator(isSelected: isSelected, accessibilityLabel: selectionLabel)
      }
      content
    }
  }
}
