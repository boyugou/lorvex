import SwiftUI

/// Preview exactly the first decision the button opens. The summary is a hint,
/// never an approval control. Keep it out of the way of the task name.
public struct LorvexSuggestionPreview: View {
  private let label: String
  private let count: Int
  private let first: TaskSuggestion
  private let deadlineLabel: String

  public init(label: String, count: Int, first: TaskSuggestion, deadlineLabel: String) {
    self.label = label
    self.count = count
    self.first = first
    self.deadlineLabel = deadlineLabel
  }

  private var detail: String? {
    switch first.action {
    case .deadline: deadlineLabel
    case .create(let proposal): proposal.draft.recurrence?.localizedCadence(anchorDay: proposal.draft.dueDate)
    }
  }

  public var body: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
          heading
          title
          if let detail {
            Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
          }
        }
        .fixedSize(horizontal: true, vertical: false)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
            heading.layoutPriority(1)
            if let detail {
              ViewThatFits(in: .horizontal) {
                Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).fixedSize()
                Color.clear.frame(width: 0, height: 0)
              }
            }
          }
          title
        }
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary).accessibilityHidden(true)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: label + " " + count.formatted()))
    .accessibilityValue(Text(verbatim: [first.title, detail].compactMap { $0 }.joined(separator: ", ")))
  }

  private var title: some View {
    Text(userContent: first.title)
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
      .foregroundStyle(.primary)
      .lineLimitUnlessAccessibilitySize(2)
  }

  private var heading: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
      Text(verbatim: label)
      Text(count, format: .number).monospacedDigit().fixedSize()
    }
    .font(.footnote.weight(.medium))
    .foregroundStyle(LorvexDesign.Palette.accent)
  }
}
