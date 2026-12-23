import LorvexCore
import SwiftUI

enum WorkspacePeriodNavigationMetrics {
  static let compactWidth: CGFloat = 128

  static func needsHeader(available: CGFloat?) -> Bool {
    guard let available else { return false }
    return available < compactWidth
  }

  static func width(available: CGFloat?, showsDate: Bool = true) -> CGFloat {
    min(showsDate ? 420 : undatedWidth, max(compactWidth, available ?? 200))
  }

  /// The arrows, the return action in words and the date button.
  static let undatedWidth: CGFloat = compactWidth + returnTitleWidth - returnIconWidth
  static let returnTitleWidth: CGFloat = 72
  static let returnIconWidth: CGFloat = 14

  /// The date takes the space first. On smaller windows the return action
  /// keeps the icon and its full spoken label.
  static func returnWidth(in width: CGFloat, showsDate: Bool) -> CGFloat {
    width >= (showsDate ? 348 : undatedWidth) ? returnTitleWidth : returnIconWidth
  }

  static func showsDateText(available: CGFloat?) -> Bool {
    // The arrows, return action and chevron use about 115 points.
    // At 192 a Chinese week already loses the middle of its range.
    // Switch by space alone so stepping between dates stays stable.
    width(available: available) >= 244
  }
}

/// The period controls move together, including in Calendar’s compact header.
/// Window geometry determines the item's width. The repeated actions lead
/// the date, so the formatted range cannot move their hit targets.
struct WorkspacePeriodNavigation<DatePicker: View>: View {
  let availableWidth: CGFloat?
  let previousTitle: String
  let nextTitle: String
  let currentTitle: String
  let identifierPrefix: String
  let currentIdentifier: String
  let isViewingCurrent: Bool
  /// Off where the page's title, which never scrolls away, is the period.
  var showsDate = true
  var canStepForward = true
  var shortcutsEnabled = true
  let step: (Int) -> Void
  let jumpToCurrent: () -> Void
  @ViewBuilder let datePicker: (LorvexDateChip.Style) -> DatePicker

  private var width: CGFloat {
    WorkspacePeriodNavigationMetrics.width(available: availableWidth, showsDate: showsDate)
  }

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      HStack(spacing: LorvexDesign.Spacing.xxs) {
        Button {
          step(-1)
        } label: {
          arrow("chevron.backward", title: previousTitle)
        }
        .help(previousTitle)
        .accessibilityIdentifier("\(identifierPrefix).prev")
        .lorvexStepShortcut(.backward, isEnabled: shortcutsEnabled)

        Button {
          step(1)
        } label: {
          arrow("chevron.forward", title: nextTitle)
        }
        .help(nextTitle)
        .accessibilityIdentifier("\(identifierPrefix).next")
        .lorvexStepShortcut(.forward, isEnabled: shortcutsEnabled && canStepForward)
        .disabled(!canStepForward)
      }

      Button(action: jumpToCurrent) {
        ViewThatFits(in: .horizontal) {
          Text(currentTitle).fixedSize()
          Image(systemName: "arrow.uturn.backward")
        }
        .font(LorvexDesign.Typography.secondaryText)
        .frame(width: WorkspacePeriodNavigationMetrics.returnWidth(in: width, showsDate: showsDate))
      }
      .help(currentTitle)
      .accessibilityLabel(currentTitle)
      .accessibilityIdentifier(currentIdentifier)
      .disabled(isViewingCurrent)

      datePicker(
        showsDate && WorkspacePeriodNavigationMetrics.showsDateText(available: availableWidth)
          ? .toolbarRange : .toolbarCompact
      )
      .accessibilityIdentifier("\(identifierPrefix).datepicker")
    }
    .buttonStyle(WorkspaceToolbarButtonStyle())
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .background(LorvexDesign.Palette.insetFill, in: Capsule())
    .frame(width: width, alignment: .leading)
  }

  private func arrow(_ symbol: String, title: String) -> some View {
    Image(systemName: symbol)
      .font(LorvexDesign.Typography.secondaryText)
      .frame(width: 12)
      .accessibilityLabel(title)
  }
}
