#if os(iOS) || os(macOS)
  import SwiftUI

  /// The saved entry in reading order. The surrounding page owns navigation,
  /// empty states and related activity.
  public struct LorvexJournalEntryBody: View {
    let review: DailyReviewEntry
    let feeling: (Int) -> String
    let energy: (Int) -> String

    let actions: DailyJournalActions?

    public init(
      review: DailyReviewEntry, feeling: @escaping (Int) -> String, energy: @escaping (Int) -> String,
      actions: DailyJournalActions? = nil
    ) {
      self.actions = actions
      self.review = review
      self.feeling = feeling
      self.energy = energy
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        #if os(macOS)
          if review.summary.trimmedNilIfEmpty != nil {
            Text(userContent: review.summary)
              .font(LorvexDesign.Typography.primaryText)
              .lineSpacing(LorvexDesign.Spacing.xs)
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
          }
        #else
          written(String(localized: "review.calm.note", defaultValue: "Note", bundle: CoreL10n.bundle), review.summary)
        #endif
        written(WeekJournalCopy.wins, review.wins)
        if review.blockers.trimmedNilIfEmpty != nil {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            written(WeekJournalCopy.blockers, review.blockers)
            actions
          }
        }
        written(WeekJournalCopy.learnings, review.learnings)
        #if os(macOS)
          if review.mood != nil || review.energyLevel != nil {
            LorvexFlowLayout(spacing: LorvexDesign.Spacing.xl, lineSpacing: LorvexDesign.Spacing.m, fillsWidth: true) {
              ratings
            }
          }
        #else
          ratings
        #endif
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func written(_ label: String, _ text: String?) -> some View {
      if let text, text.trimmedNilIfEmpty != nil {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          LorvexPageLabel(label).accessibilityAddTraits(.isHeader)
          Text(userContent: text)
            .font(LorvexDesign.Typography.primaryText)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
      }
    }

    @ViewBuilder private var ratings: some View {
      if let mood = review.mood {
        rating(
          String(localized: "review.calm.feel", defaultValue: "How did it feel?", bundle: CoreL10n.bundle),
          mark: .mood, level: mood, word: feeling(mood), value: WeekJournalCopy.mood(mood), id: "reviews.readonly.mood")
      }
      if let level = review.energyLevel {
        rating(
          String(localized: "review.field.energy", defaultValue: "Energy", bundle: CoreL10n.bundle),
          mark: .energy, level: level, word: energy(level), value: WeekJournalCopy.energy(level),
          id: "reviews.readonly.energy")
      }
    }

    private func rating(
      _ label: String, mark: LorvexRatingScale.Illustration, level: Int, word: String, value: String, id: String
    ) -> some View {
      LabeledContent(label, value: word)
        .font(LorvexDesign.Typography.primaryText)
        #if os(macOS)
          .labeledContentStyle(ReadingRating(mark: mark, level: level))
        #endif
        .accessibilityValue("\(word), \(value)")
        .accessibilityIdentifier(id)
    }
  }

  #if os(macOS)
    /// Keep the same face and battery as the writing scale, without
    /// turning a saved rating into another control.
    private struct ReadingRating: LabeledContentStyle {
      let mark: LorvexRatingScale.Illustration
      let level: Int

      func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: LorvexDesign.Spacing.s) {
          LorvexRatingMark(kind: mark, level: level, selected: true)
            .frame(width: 26, height: 26)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            configuration.label
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
            configuration.content.font(LorvexDesign.Typography.primaryEmphasis)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
      }
    }
  #endif
#endif
