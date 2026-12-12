import LorvexCore
import SwiftUI

/// Read the three periods in order. A narrow pane or larger text gets
/// one label and count per line, keeping each number with its period.
struct MobileHabitCatalogHeader: View {
  let habits: [LorvexHabit]
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let buckets = HabitCatalogProgress(habits: habits).buckets
    if let first = buckets.first {
      // At most three periods. Keep both candidates static so SwiftUI
      // can measure the entire row before choosing a layout.
      let second = buckets.dropFirst().first
      let third = buckets.dropFirst(2).first
      let rows = VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        stacked(first)
        if let second { stacked(second) }
        if let third { stacked(third) }
      }
      Group {
        if typeSize.isAccessibilitySize && second != nil {
          rows
        } else {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.l) {
              inline(first)
              if let second { inline(second) }
              if let third { inline(third) }
            }
            rows
          }
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .textCase(nil)
      .font(.subheadline)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("mobileHabits.progress")
    }
  }

  private func inline(_ bucket: HabitCatalogProgress.Bucket) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
      title(bucket)
      count(bucket)
    }
    .fixedSize()
  }

  private func stacked(_ bucket: HabitCatalogProgress.Bucket) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      title(bucket)
      Spacer(minLength: 0)
      count(bucket)
    }
    .font(.footnote)
  }

  private func title(_ bucket: HabitCatalogProgress.Bucket) -> some View {
    Text(MobileHabitCheckInCopy.periodTitle(bucket.period))
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
  }

  private func count(_ bucket: HabitCatalogProgress.Bucket) -> some View {
    Text(verbatim: "\(bucket.completed.formatted())/\(bucket.total.formatted())")
      .fontWeight(.semibold)
      .monospacedDigit()
      .foregroundStyle(Color.primary)
      .fixedSize()
  }
}
