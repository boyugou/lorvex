import LorvexCore
import SwiftUI

#if os(macOS)
  import AppKit
#endif

/// One set field of the item an inspector shows (a task, a habit), drawn as
/// a row of its properties.
struct InspectorPropertyRow: Identifiable {
  let id: String
  let systemImage: String
  let label: String
  let value: String
  /// A state color for the value and its icon (an overdue deadline, a high
  /// priority); nil draws the value in the primary style.
  var tint: Color? = nil
  /// The value is text the user wrote, such as a task's title, rather than
  /// the app's words: it is typeset by the rules of its own script and kept
  /// to two lines.
  var isUserContent = false
  var isPlaceholder = false
}

/// Reuse the field's symbol when it moves between the available and set fields.
struct InspectorPropertyAddition: Identifiable {
  let id: String
  let systemImage: String
  let label: String
}

/// The width of the field-name column in an inspector's property rows.
enum InspectorPropertyMetrics {
  /// Leave a gap after short names without consuming space needed by dates.
  static let minimumLabelWidth: CGFloat = 56
  /// The widest the column grows for a long translation; a name wider than
  /// this wraps onto a second line, so the value keeps its room.
  static let maximumLabelWidth: CGFloat = 96

  /// The column's width at the default text size for `labels`: the widest
  /// field name on one line in the label font, between ``minimumLabelWidth``
  /// and ``maximumLabelWidth``. The Greek name for priority is wider than the
  /// English names the minimum was set for. Callers scale the result with the
  /// text, as the names scale.
  @MainActor static func labelWidth(fitting labels: [String]) -> CGFloat {
    let key = labels.joined(separator: "\u{1F}")
    if let cached = fittedLabelWidths[key] { return cached }
    #if os(macOS)
      let font = NSFont.preferredFont(forTextStyle: .callout)
      let widest = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
      let width = min(maximumLabelWidth, max(minimumLabelWidth, widest.rounded(.up) + 2))
    #else
      let width = minimumLabelWidth
    #endif
    fittedLabelWidths[key] = width
    return width
  }

  @MainActor private static var fittedLabelWidths: [String: CGFloat] = [:]
}

/// An inspector's fields as rows, one per set field: an icon, the field's
/// name in the secondary style, and its value. Clicking a row (or the
/// addition for a field the item does not carry yet) opens that one field's
/// editor. The task and habit inspectors share it, so a field reads and edits
/// the same way in both.
///
/// Most fields open their editor in a popover (`editor`). A field whose ids
/// are in `menuFieldIDs` opens a native menu instead (`menuItems`), for a
/// short fixed set of choices such as priority; such a menu may also offer a
/// "Custom…" item that calls its `openEditor` argument to show the popover.
/// The caller supplies values that reflect edits as they are made, so a row
/// shows its new value while its editor is still open. An edit that sets an
/// added field or clears a set one moves it between the additions and the
/// rows; the field keeps its control as it moves, so its editor stays open on
/// it. A popover editor that saves on close does so from its own
/// `onDisappear`, which runs when the popover closes.
///
/// `idPrefix` starts every accessibility identifier: `<prefix>.properties`
/// for the whole group, `<prefix>.row.<field id>` for a row, and
/// `<prefix>.addField.<field id>` for an addition.
struct InspectorProperties<Editor: View, MenuItems: View>: View {
  let rows: [InspectorPropertyRow]
  let additions: [InspectorPropertyAddition]
  let idPrefix: String
  var menuFieldIDs: Set<String> = []
  @ViewBuilder var editor: (String) -> Editor
  @ViewBuilder var menuItems: (_ id: String, _ openEditor: @escaping () -> Void) -> MenuItems

  @State private var editingID: String?
  @ScaledMetric(relativeTo: .callout) private var labelScale: CGFloat = 1

  /// The rows, then the additions, in one sequence keyed by field id, so a
  /// field that moves between the two keeps its control and the popover it
  /// anchors.
  private var fields: [Field] {
    rows.map(Field.row) + additions.map(Field.addition)
  }

  var body: some View {
    let labelWidth = InspectorPropertyMetrics.labelWidth(fitting: rows.map(\.label)) * labelScale
    InspectorPanel(accessibilityIdentifier: "\(idPrefix).properties", padding: LorvexDesign.Spacing.s) {
      InspectorPropertiesLayout(hasDivider: !rows.isEmpty && !additions.isEmpty) {
        if !rows.isEmpty && !additions.isEmpty {
          Divider().accessibilityHidden(true)
        }
        ForEach(fields) { field in
          control(field.id) { isActive in
            switch field {
            case .row(let row):
              InspectorPropertyRowLabel(
                row: row, labelWidth: labelWidth, isMenu: menuFieldIDs.contains(field.id), isActive: isActive)
            case .addition(let addition): InspectorPropertyAdditionLabel(addition: addition, isActive: isActive)
            }
          }
          .layoutValue(key: InspectorPropertyIsRow.self, value: field.isRow)
          .accessibilityIdentifier(
            field.isRow ? "\(idPrefix).row.\(field.id)" : "\(idPrefix).addField.\(field.id)")
        }
      }
      .accessibilityElement(children: .contain)
    }
    .reduceMotionAnimation(LorvexDesign.Motion.standard, value: rows.map(\.id))
  }

  /// The control behind a row or an addition: a menu for the menu fields, a
  /// button that opens the popover editor for the rest. Both anchor the
  /// popover, so a menu's "Custom…" item opens it in place.
  @ViewBuilder
  private func control<Label: View>(_ id: String, @ViewBuilder label: @escaping (Bool) -> Label) -> some View {
    Group {
      if menuFieldIDs.contains(id) {
        Menu {
          menuItems(id) { editingID = id }
        } label: {
          label(editingID == id)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
      } else {
        Button {
          editingID = id
        } label: {
          label(editingID == id)
        }
        .buttonStyle(.plain)
      }
    }
    .popover(isPresented: presentation(for: id), arrowEdge: .leading) {
      editor(id)
        .padding(LorvexDesign.Spacing.m)
        .frame(minWidth: 280)
        .background(.windowBackground)
        .environment(\.inspectorPanelInPopover, true)
    }
  }

  private func presentation(for id: String) -> Binding<Bool> {
    Binding(
      get: { editingID == id },
      set: { if !$0, editingID == id { editingID = nil } })
  }
}

/// Optional fields retain their menu or button while changing presentation.
private struct InspectorPropertyAdditionLabel: View {
  let addition: InspectorPropertyAddition
  let isActive: Bool

  @State private var hovering = false
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let engaged = isActive || hovering
    let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
    VStack(spacing: LorvexDesign.Spacing.xs) {
      Image(systemName: addition.systemImage)
        .accessibilityHidden(true)
        .font(LorvexDesign.Typography.primaryText)
        .frame(height: 17)
      Text(addition.label)
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(engaged ? LorvexDesign.Palette.accent : LorvexDesign.Palette.taskMetadata)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(
      isActive ? LorvexDesign.Palette.selectionFill : hovering ? LorvexDesign.Palette.hoverFill : .clear, in: shape
    )
    .overlay {
      if contrast == .increased {
        shape.strokeBorder(.secondary, lineWidth: 1)
      }
    }
    .contentShape(shape)
    .onHover { hovering = $0 }
  }
}

extension InspectorProperties {
  /// One field as the properties show it: a row while set, an addition
  /// while not.
  private enum Field: Identifiable {
    case row(InspectorPropertyRow)
    case addition(InspectorPropertyAddition)

    var id: String {
      switch self {
      case .row(let row): row.id
      case .addition(let addition): addition.id
      }
    }

    var isRow: Bool {
      if case .row = self { true } else { false }
    }
  }
}

/// Whether a subview of ``InspectorPropertiesLayout`` is a row; the rest are
/// additions.
private struct InspectorPropertyIsRow: LayoutValueKey {
  static let defaultValue = false
}

/// Keep one control per property when it moves between a row and an action.
/// Place the divider independently so it never breaks the field identity.
private struct InspectorPropertiesLayout: Layout {
  let hasDivider: Bool

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    arrange(subviews, width: proposal.width, origin: nil)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
    _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
  }

  private func arrange(_ subviews: Subviews, width: CGFloat?, origin: CGPoint?) -> CGSize {
    // SwiftUI also overloads subscripting to select a sequence of indices.
    // Slice the small array of controls with ordinary collection semantics.
    let fields = Array(subviews).dropFirst(hasDivider ? 1 : 0)
    let split = fields.firstIndex { !$0[InspectorPropertyIsRow.self] } ?? fields.endIndex
    let rows = fields[..<split]
    let additions = fields[split...]
    let idealWidths = additions.map { $0.sizeThatFits(.unspecified).width }
    let width =
      width.flatMap { $0.isFinite ? $0 : nil }
      ?? max(rows.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0, idealWidths.reduce(0, +))
    let full = ProposedViewSize(width: width, height: nil)
    var y: CGFloat = 0
    func placeRow(_ view: LayoutSubview) {
      if let origin {
        view.place(at: CGPoint(x: origin.x, y: origin.y + y), anchor: .topLeading, proposal: full)
      }
      y += view.sizeThatFits(full).height
    }
    for row in rows { placeRow(row) }
    if hasDivider, let divider = subviews.first {
      y += LorvexDesign.Spacing.sm
      placeRow(divider)
      y += LorvexDesign.Spacing.xs
    }
    let lines = InspectorPropertyMetrics.actionLines(widths: idealWidths, available: width)
    var remaining = additions
    for widths in lines {
      let line = zip(remaining, widths)
      let height =
        line.map { item, slot in
          item.sizeThatFits(ProposedViewSize(width: slot, height: nil)).height
        }.max() ?? 0
      if let origin {
        var x = origin.x
        for (item, slot) in line {
          item.place(
            at: CGPoint(x: x, y: origin.y + y), anchor: .topLeading,
            proposal: ProposedViewSize(width: slot, height: height))
          x += slot + LorvexDesign.Spacing.xs
        }
      }
      remaining = remaining.dropFirst(widths.count)
      y += height
      if !remaining.isEmpty { y += LorvexDesign.Spacing.xs }
    }
    return CGSize(width: width, height: y)
  }
}

extension InspectorPropertyMetrics {
  /// Prefer equal targets. Let longer translations borrow spare room from
  /// short ones before adding a row. Split five controls as 3+2, not 4+1.
  static func actionLines(widths: [CGFloat], available: CGFloat) -> [[CGFloat]] {
    let gap = LorvexDesign.Spacing.xs
    let minimums = widths.map { max(40, $0.rounded(.up)) }
    for index in minimums.indices {
      let count = index + 1
      var remaining = minimums[...]
      var lines: [[CGFloat]] = []
      for row in 0..<count {
        let length = widths.count / count + (row < widths.count % count ? 1 : 0)
        let line = remaining.prefix(length)
        let room = available - CGFloat(length - 1) * gap
        let spare = room - line.reduce(0, +)
        guard spare >= 0 || length == 1 else { break }
        let equal = room / CGFloat(length)
        if length == 1 || line.allSatisfy({ $0 <= equal }) {
          lines.append(Array(repeating: max(0, equal), count: length))
        } else {
          lines.append(line.map { $0 + spare / CGFloat(length) })
        }
        remaining = remaining.dropFirst(length)
      }
      if remaining.isEmpty { return lines }
    }
    return []
  }
}

extension InspectorProperties where MenuItems == EmptyView {
  /// Properties whose every field opens a popover editor.
  init(
    rows: [InspectorPropertyRow],
    additions: [InspectorPropertyAddition],
    idPrefix: String,
    @ViewBuilder editor: @escaping (String) -> Editor
  ) {
    self.init(
      rows: rows, additions: additions, idPrefix: idPrefix, editor: editor,
      menuItems: { _, _ in EmptyView() })
  }
}

/// The columns every property row shares: the icon, the field's name, and its
/// value, on one first baseline.
private struct InspectorPropertyColumns<Value: View>: View {
  let systemImage: String
  let label: String
  let labelWidth: CGFloat
  var tint: Color? = nil
  @ViewBuilder let value: () -> Value

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Image(systemName: systemImage)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
        .frame(width: 18)
        .accessibilityHidden(true)
      Text(label)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .lineLimit(2)
        .frame(width: labelWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      value()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

/// A property that states a fact and opens no editor, such as an event's time:
/// it has an editable row's columns and spacing, with nothing that answers the
/// pointer. `content` holds the value's lines, one under another.
struct InspectorFactRow<Content: View>: View {
  let systemImage: String
  let label: String
  let labelWidth: CGFloat
  @ViewBuilder let content: () -> Content

  var body: some View {
    InspectorPropertyColumns(systemImage: systemImage, label: label, labelWidth: labelWidth) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) { content() }
    }
    .padding(.horizontal, LorvexDesign.Spacing.xs)
    .padding(.vertical, LorvexDesign.Spacing.sm)
  }
}

/// A property row's face: the icon, the field name, and the value, on a
/// surface that fills faintly under the pointer and while its editor is open.
private struct InspectorPropertyRowLabel: View {
  let row: InspectorPropertyRow
  let labelWidth: CGFloat
  let isMenu: Bool
  let isActive: Bool

  @State private var isHovering = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      InspectorPropertyColumns(
        systemImage: row.systemImage, label: row.label, labelWidth: labelWidth, tint: row.tint
      ) {
        (row.isUserContent ? Text(userContent: row.value) : Text(row.value))
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(
            row.isPlaceholder
              ? AnyShapeStyle(LorvexDesign.Palette.accent)
              : row.tint.map { AnyShapeStyle(LorvexDesign.Palette.textTint($0)) } ?? AnyShapeStyle(.primary)
          )
          .lineLimit(row.isUserContent ? 2 : nil)
          .fixedSize(horizontal: false, vertical: true)
      }
      Image(systemName: isMenu ? "chevron.down" : "pencil")
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .opacity(isHovering || isActive ? 1 : isMenu ? 0.65 : 0)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, LorvexDesign.Spacing.xs)
    .padding(.vertical, LorvexDesign.Spacing.sm)
    .background(
      RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
        .fill(isActive ? LorvexDesign.Palette.selectionFill : isHovering ? LorvexDesign.Palette.hoverFill : .clear)
    )
    .contentShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous))
    .onHover { isHovering = $0 }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
  }
}
