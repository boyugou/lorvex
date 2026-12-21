import LorvexCore
import SwiftUI

/// A task row's metadata in the footnote style: the hand-off marker, the
/// task's time today, its due date (red once overdue, orange when due today or
/// tomorrow), a repeat glyph, then the estimate and up to two tags, joined by
/// dots.
///
/// At standard sizes, wrap the essential facts before giving space to tags.
/// At accessibility sizes keep every fact, including the estimate and tags.
struct MobileTaskMetadataLine: View {
  /// The task's hand-off to the assistant, leading the line: neutral while the
  /// assistant holds the task, in the accent once it replied.
  var delegation: LorvexTaskDelegationMarker? = nil
  /// The task's time today ("10:55 AM – 11:55 AM"), leading the line after
  /// the hand-off marker.
  let timeLabel: String?
  /// The time is running now ("Until 12:30 PM"), which tints it the accent color.
  var timeIsRunning: Bool = false
  /// The due date relative to today ("yesterday", "in 4d").
  let dueLabel: String?
  /// Whether the due date has passed, which tints it red.
  let isOverdue: Bool
  /// Whether the due date is today or tomorrow, which tints it orange.
  var isDueSoon: Bool = false
  let repeats: Bool
  /// The estimate, then up to two tags, most important first: on one line the
  /// last of them give way first.
  let calmLabels: [String]
  var searchList: String? = nil
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        wrappingLine
      } else {
        compactFacts
      }
    }
    .font(.footnote)
  }

  private var compactFacts: some View {
    let hasFacts = delegation != nil || timeLabel != nil || dueLabel != nil || repeats || searchList != nil
    return HStack(alignment: .top, spacing: LorvexDesign.Spacing.xs) {
      if hasFacts {
        LorvexFlowLayout(spacing: LorvexDesign.Spacing.s, lineSpacing: LorvexDesign.Spacing.xxs) {
          if let delegation {
            glyphed(LorvexTaskDelegationMarker.systemImage, MobileTaskDisplayText.delegation(delegation))
              .foregroundStyle(LorvexDesign.Palette.taskMetadataTint(delegation.tint))
              .accessibilityIdentifier("mobile.task.row.delegation")
          }
          if let timeLabel { glyphed("clock", timeLabel).foregroundStyle(timeStyle) }
          if let dueLabel { glyphed(dueSymbol, dueLabel).foregroundStyle(dueStyle) }
          if let searchList {
            glyphed("folder", searchList)
              .foregroundStyle(LorvexDesign.Palette.taskMetadata)
              .lineLimit(1)
              .truncationMode(.middle)
          }
          if repeats {
            Image(systemName: "repeat").foregroundStyle(LorvexDesign.Palette.taskMetadata).accessibilityHidden(true)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
      }
      if !calmLabels.isEmpty {
        LorvexWholeLabelsLine(
          calmLabels, leadingSeparator: hasFacts, spacing: LorvexDesign.Spacing.xs)
      }
    }
  }

  /// Every item as one text. A no-break space ties each glyph to its label
  /// and each dot to the item before it. At large sizes let phrases wrap
  /// between words rather than splitting the last word down the middle.
  private var wrappingLine: Text {
    var items: [Text] = []
    if let delegation {
      items.append(
        glyphed(LorvexTaskDelegationMarker.systemImage, MobileTaskDisplayText.delegation(delegation))
          .foregroundStyle(LorvexDesign.Palette.taskMetadataTint(delegation.tint)))
    }
    if let timeLabel {
      items.append(glyphed("clock", timeLabel).foregroundStyle(timeStyle))
    }
    if let dueLabel {
      items.append(glyphed(dueSymbol, dueLabel).foregroundStyle(dueStyle))
    }
    if repeats {
      items.append(Text(Image(systemName: "repeat")).foregroundStyle(LorvexDesign.Palette.taskMetadata))
    }
    if let searchList {
      items.append(glyphed("folder", searchList).foregroundStyle(LorvexDesign.Palette.taskMetadata))
    }
    items += calmLabels.map { Text(verbatim: $0).foregroundStyle(LorvexDesign.Palette.taskMetadata) }
    guard let first = items.first else { return Text(verbatim: "") }
    let dot = Text(verbatim: "\u{00A0}·").foregroundStyle(LorvexDesign.Palette.taskMetadata)
    return items.dropFirst().reduce(first) { line, item in Text("\(line)\(dot) \(item)") }
  }

  private func glyphed(_ symbol: String, _ label: String) -> Text {
    let label = Text(verbatim: dynamicTypeSize.isAccessibilitySize ? label : lorvexUnbreakable(label)).monospacedDigit()
    return Text("\(Image(systemName: symbol))\u{00A0}\(label)")
  }

  private var timeStyle: AnyShapeStyle {
    timeIsRunning
      ? AnyShapeStyle(LorvexDesign.Palette.taskMetadataTint(LorvexDesign.Palette.accent))
      : AnyShapeStyle(LorvexDesign.Palette.taskMetadata)
  }

  private var dueSymbol: String {
    isOverdue ? "clock.badge.exclamationmark" : "calendar"
  }

  private var dueStyle: AnyShapeStyle {
    if isOverdue { return AnyShapeStyle(LorvexDesign.Palette.taskMetadataTint(LorvexDesign.Palette.overdue)) }
    return isDueSoon
      ? AnyShapeStyle(LorvexDesign.Palette.taskMetadataTint(LorvexDesign.Palette.dueSoon))
      : AnyShapeStyle(LorvexDesign.Palette.taskMetadata)
  }
}
