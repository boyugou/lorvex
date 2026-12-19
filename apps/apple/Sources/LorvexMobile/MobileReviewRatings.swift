import LorvexCore
import SwiftUI

/// A quick check-in takes one tap per question. The adjacent menu spells out
/// the choices and offers a named Clear action as well as the tap-to-clear.
struct MobileReviewRatings: View {
  @Binding var mood: Int?
  @Binding var energy: Int?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  private typealias Copy = MobileReviewCalmCopy

  var body: some View {
    ViewThatFits(in: .horizontal) {
      if dynamicTypeSize < .xxLarge { pair(stacked: false) }
      pair(stacked: true)
    }
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .lorvexCard(padding: LorvexDesign.Spacing.s)
    .accessibilityElement(children: .contain)
    .sensoryFeedback(.selection, trigger: mood)
    .sensoryFeedback(.selection, trigger: energy)
  }

  private func pair(stacked: Bool) -> some View {
    Grid(alignment: .leading, horizontalSpacing: LorvexDesign.Spacing.s, verticalSpacing: LorvexDesign.Spacing.xs) {
      RatingRow(
        kind: .mood, label: Copy.feelLabel, dotLabel: Copy.feelDot, word: Copy.feelWord,
        identifier: "review.daily.mood", stacked: stacked, value: $mood)
      Divider().gridCellUnsizedAxes(.horizontal)
      RatingRow(
        kind: .energy, label: Copy.energyLabel, dotLabel: Copy.energyDot, word: Copy.energyWord,
        identifier: "review.daily.energy", stacked: stacked, value: $energy)
    }
  }
}

private struct RatingRow: View {
  let kind: LorvexRatingScale.Illustration
  let label: String
  let dotLabel: (Int) -> String
  let word: (Int) -> String
  let identifier: String
  let stacked: Bool
  @Binding var value: Int?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 26

  var body: some View {
    if stacked {
      VStack(spacing: 0) {
        menu
        shortcuts
      }
    } else {
      GridRow {
        menu
        shortcuts
      }
    }
  }

  private var shortcuts: some View {
    HStack(spacing: 0) {
      ForEach(1...5, id: \.self) { level in
        choice(level)
      }
    }
  }

  private var clear: String {
    String(localized: "common.clear", defaultValue: "Clear", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private func choice(_ level: Int) -> some View {
    let selected = value == level
    return Button {
      lorvexAnimated(LorvexDesign.Motion.quick) { value = selected ? nil : level }
    } label: {
      LorvexRatingMark(kind: kind, level: level, selected: selected)
        .scaleEffect(min(iconSize, 32) / 26)
        .frame(width: 38, height: 38)
        .background(
          selected ? LorvexDesign.Palette.selectionFill : .clear,
          in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.m)
        )
        .overlay {
          if selected {
            RoundedRectangle(cornerRadius: LorvexDesign.Radius.m)
              .strokeBorder(LorvexDesign.Palette.accent, lineWidth: 1.5)
          }
        }
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(dotLabel(level))
    .accessibilityValue(word(level))
    .accessibilityHint(selected ? clear : "")
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("\(identifier).quick.\(level)")
  }

  private var menu: some View {
    let prompt = String(
      localized: "review.daily.select", defaultValue: "Select", table: "Localizable", bundle: MobileL10n.bundle)
    let selected = value
    return Menu {
      ForEach(1...5, id: \.self) { level in
        Button {
          value = level
        } label: {
          if selected == level {
            Label(word(level), systemImage: "checkmark")
          } else {
            Label(word(level), systemImage: "\(level).circle")
          }
        }
        .accessibilityValue(dotLabel(level))
        .accessibilityAddTraits(selected == level ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).\(level)")
      }
      if selected != nil {
        Divider()
        Button {
          value = nil
        } label: {
          Label(clear, systemImage: "xmark")
        }
        .accessibilityIdentifier("\(identifier).clear")
      }
    } label: {
      let inlineAnswer = stacked && !dynamicTypeSize.isAccessibilitySize
      let layout =
        inlineAnswer
        ? AnyLayout(HStackLayout(spacing: LorvexDesign.Spacing.s))
        : AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.xxs))
      layout {
        Text(label)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(Color.primary.opacity(0.72))
        if inlineAnswer { Spacer(minLength: 0) }
        HStack(spacing: LorvexDesign.Spacing.xs) {
          ZStack(alignment: .leading) {
            // Reserve the longest answer before choosing a layout. Selecting
            // another word must not move either set of tap targets.
            if !stacked {
              ForEach(1...5, id: \.self) { level in
                Text(MobileReviewCalmCopy.feelWord(level)).hidden()
                Text(MobileReviewCalmCopy.energyWord(level)).hidden()
              }
              Text(prompt).hidden()
            }
            Text(selected.map(word) ?? prompt)
              .fontWeight(selected == nil ? .regular : .semibold)
              .foregroundStyle(Color.primary.opacity(selected == nil ? 0.72 : 1))
          }
          .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
          Image(systemName: "chevron.down")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
        }
      }
      .fixedSize(horizontal: !stacked, vertical: true)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: stacked ? .infinity : nil, alignment: .leading)
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .menuOrder(.fixed)
    .buttonStyle(.plain)
    .accessibilityLabel(label)
    .accessibilityValue(selected.map { [word($0), dotLabel($0)].joined(separator: ", ") } ?? prompt)
    .accessibilityIdentifier(identifier)
    // Read both answers before walking the individual shortcuts.
    .accessibilitySortPriority(1)
  }
}
