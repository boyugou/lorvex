import LorvexCore
import SwiftUI

/// ⌘K command palette: a focused search field over a grouped result list for
/// fast keyboard-driven navigation to workspaces and lists, task search, quick
/// capture, and global actions. `CommandPaletteResults` builds the rows,
/// `CommandPaletteIntent` decides which lead, and `CommandPaletteModel` holds
/// the state; this view owns layout, focus, and keys.
///
/// The panel is as tall as its rows, up to a limit, and hangs from a fixed top
/// edge. AppKit centers a sheet in its window, so a sheet that grew with the
/// rows would move the field under the typing. The sheet therefore keeps one
/// size, clear around the panel, and only the panel's lower edge moves.
struct CommandPaletteView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openWindow) private var openWindow
  @State private var model: CommandPaletteModel

  /// `initialQuery` opens the palette already filtered; the preview tour uses
  /// it to capture a typed state.
  init(store: AppStore, initialQuery: String = "") {
    self.init(model: CommandPaletteModel(store: store, query: initialQuery))
  }

  init(model: CommandPaletteModel) {
    _model = State(initialValue: model)
  }

  var body: some View {
    VStack(spacing: 0) {
      CommandPaletteField(model: model)
      Divider()
      CommandPaletteList(model: model)
      if let pinned = model.shown.pinned {
        Divider()
        CommandPaletteRows(rows: pinned.results, model: model)
          .padding(.vertical, LorvexDesign.Spacing.sm)
      }
    }
    .frame(width: CommandPaletteMetrics.width)
    .background { CommandPaletteSheetWindow { model.cancel() } }
    .floatingWritingSurface()
    .frame(height: CommandPaletteMetrics.sheetHeight, alignment: .top)
    .presentationBackground(.clear)
    // A single-line TextField does not consume vertical arrows, so the palette
    // can move the highlight while the field keeps text focus.
    .onKeyPress(.upArrow) {
      model.moveHighlight(-1)
      return .handled
    }
    .onKeyPress(.downArrow) {
      model.moveHighlight(1)
      return .handled
    }
    .onExitCommand { model.cancel() }
    .onDisappear { model.finish() }
    .task {
      model.close = { dismiss() }
      model.openWindow = { openWindow($0) }
      model.start()
    }
  }
}

enum CommandPaletteMetrics {
  static let width: CGFloat = 600
  /// The tallest the list grows before it scrolls: about eight two-line rows.
  static let listLimit: CGFloat = 392
  /// The least a row takes: a title alone, and a title with a line under it.
  static let rowMinHeight: CGFloat = 32
  static let detailRowMinHeight: CGFloat = 44
  /// Room for the field, the longest list, and the pinned New Task rows with
  /// their chips on two lines, with the shadow's margin above and below.
  static let sheetHeight: CGFloat = 600
  static let iconWidth: CGFloat = 20

  /// The width of what a row says. A scroll bar that is always shown takes its
  /// room from a list only once the list overflows, so the room is kept from
  /// the start and the trailing column stays put while results change.
  @MainActor static var rowWidth: CGFloat {
    let scrollBar =
      NSScroller.preferredScrollerStyle == .legacy
      ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    return width - 2 * LorvexDesign.Spacing.s - scrollBar
  }
}

private struct CommandPaletteField: View {
  @Bindable var model: CommandPaletteModel
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(.secondary)
        .frame(width: CommandPaletteMetrics.iconWidth)
        .opacity(model.showsProgress ? 0 : 1)
        .accessibilityHidden(true)
        .overlay {
          if model.showsProgress {
            ProgressView()
              .controlSize(.small)
              .accessibilityLabel(
                String(
                  localized: "common.loading", defaultValue: "Loading", table: "Localizable", bundle: LorvexL10n.bundle)
              )
              .accessibilityIdentifier("commandPalette.loading")
          }
        }
      TextField(
        String(
          localized: "command_palette.search.placeholder",
          defaultValue: "Search tasks, navigate, or capture…",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ),
        text: $model.query
      )
      .textFieldStyle(.plain)
      .focused($focused)
      .onSubmit { model.runHighlighted() }
      .lorvexSingleLine($model.query)
      .accessibilityIdentifier("commandPalette.field")
    }
    .font(LorvexDesign.Typography.primaryText)
    .padding(.horizontal, LorvexDesign.Spacing.s + LorvexDesign.Spacing.s)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .task { focused = true }
  }
}

private struct CommandPaletteList: View {
  let model: CommandPaletteModel

  var body: some View {
    let overflows = model.shown.overflows
    ScrollViewReader { proxy in
      LorvexScrollView {
        // Fitting the panel to its rows builds and measures all of them. A list
        // sure to scroll needs no fitting, so it builds only the rows in view.
        Group {
          if overflows {
            LazyVStack(alignment: .leading, spacing: 0) { groups }
          } else {
            VStack(alignment: .leading, spacing: 0) { groups }
          }
        }
        .padding(.vertical, LorvexDesign.Spacing.sm)
        .id(Self.top)
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(height: overflows ? CommandPaletteMetrics.listLimit : nil)
      .frame(maxHeight: CommandPaletteMetrics.listLimit)
      .fixedSize(horizontal: false, vertical: true)
      .onChange(of: model.shown.line) { proxy.scrollTo(Self.top, anchor: .top) }
      .onChange(of: model.keyboardMoves) {
        // The first row brings its group's name back into view with it.
        if model.highlightedIndex == 0 {
          proxy.scrollTo(Self.top, anchor: .top)
        } else if let id = model.highlightedID {
          proxy.scrollTo(id)
        }
      }
    }
  }

  private static let top = "commandPalette.top"

  @ViewBuilder private var groups: some View {
    if let searchError = model.searchError {
      errorBanner(searchError)
    }
    ForEach(model.shown.listed) { group in
      // The New Task rows say what they do; every other group is named.
      if !group.isNewTask {
        Text(group.localizedTitle)
          .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
          .foregroundStyle(.secondary)
          .padding(.horizontal, LorvexDesign.Spacing.s + LorvexDesign.Spacing.s)
          .padding(.top, LorvexDesign.Spacing.s)
          .padding(.bottom, LorvexDesign.Spacing.xs)
          .accessibilityAddTraits(.isHeader)
      }
      CommandPaletteRows(rows: group.results, model: model)
    }
  }

  private func errorBanner(_ message: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(LorvexDesign.Palette.warning)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(
          LocalizedStringResource(
            "common.error", defaultValue: "Error", table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
        Text(message)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(LorvexDesign.Palette.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .accessibilityIdentifier("commandPalette.searchError")
  }
}

/// The rows of one group. The index a row runs as is its place among all the
/// palette's rows.
private struct CommandPaletteRows: View {
  let rows: [CommandPaletteResult]
  let model: CommandPaletteModel

  var body: some View {
    let first = rows.first.flatMap { row in model.shown.rows.firstIndex { $0.id == row.id } } ?? 0
    ForEach(Array(rows.enumerated()), id: \.element.id) { offset, result in
      CommandPaletteResultRow(
        result: result, query: model.shown.line, isHighlighted: first + offset == model.highlightedIndex,
        index: first + offset, model: model
      )
      .equatable()
    }
  }
}
