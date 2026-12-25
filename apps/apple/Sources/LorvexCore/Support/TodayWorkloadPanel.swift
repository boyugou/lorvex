import SwiftUI

#if os(macOS) || os(iOS)
  /// The count and estimate describe work. The last fact, when present,
  /// is a calendar count and belongs outside the work disclosure.
  struct TodayWorkloadHeadline {
    let work: [String]
    let events: String?
    var tasks: String { work.first ?? "" }

    init(facts: [String], hasMeetings: Bool) {
      events = hasMeetings ? facts.last : nil
      work = hasMeetings ? Array(facts.dropLast()) : facts
    }
  }

  struct TodayWorkloadEstimate {
    let minutes: Int?
    let missing: String?

    init(page: LorvexCalmToday, missingEstimate: String) {
      minutes = page.workMinutes
      let count = page.unestimatedCount
      missing = count > 0 ? "\(missingEstimate) · \(count.formatted())" : nil
    }

    var summary: String? {
      minutes.map { LorvexDurationFormat.minutes($0) + (missing == nil ? "" : "+") }
    }

    var spoken: [String] {
      [minutes.map { LorvexDurationFormat.minutes($0, style: .spoken) }, missing].compactMap { $0 }
    }
  }

  struct TodayWorkloadPanel: View {
    let page: LorvexCalmToday
    let nowMinutes: Int?
    let title: String
    let missingEstimate: String
    let delegated: String
    let open: (LorvexTask.ID) -> Void

    var body: some View {
      let estimate = TodayWorkloadEstimate(page: page, missingEstimate: missingEstimate)
      VStack(alignment: .leading, spacing: 0) {
        #if os(macOS)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
            Text(verbatim: title).font(LorvexDesign.Typography.primaryEmphasis)
            totals(estimate).font(LorvexDesign.Typography.sectionHeader)
          }
          .padding(LorvexDesign.Spacing.m)
          Divider()
        #endif
        LorvexScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            #if os(iOS)
              totals(estimate)
                .font(.title2.weight(.semibold))
                .padding(LorvexDesign.Spacing.s)
                .padding(.bottom, LorvexDesign.Spacing.sm)
            #endif
            ForEach(page.items) { item in
              #if os(iOS)
                if item.id != page.items.first?.id {
                  Divider().padding(.horizontal, LorvexDesign.Spacing.s)
                }
              #endif
              TodayWorkloadRow(
                item: item, nowMinutes: nowMinutes, missingEstimate: missingEstimate,
                delegated: delegated, open: { open(item.id) })
            }
          }
          .padding(LorvexDesign.Spacing.s)
        }
        .scrollBounceBehavior(.basedOnSize)
      }
      #if os(macOS)
        // A longer localized summary takes space from the scrolling list.
        .frame(maxHeight: 450)
        .fixedSize(horizontal: false, vertical: true)
      #endif
    }

    @ViewBuilder private func totals(_ estimate: TodayWorkloadEstimate) -> some View {
      if let window = page.workWindow, estimate.minutes != nil || estimate.missing != nil {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: LorvexDesign.Spacing.l) {
            needed(estimate)
            available(window)
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
            needed(estimate)
            available(window)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
      } else if let total = estimate.minutes {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Image(systemName: "clock").accessibilityHidden(true).foregroundStyle(LorvexDesign.Palette.accent)
          duration(total, partial: estimate.missing != nil)
          Spacer(minLength: 0)
          if let missing = estimate.missing { caption(missing) }
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }

    private func needed(_ estimate: TodayWorkloadEstimate) -> some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        heading(
          "checklist", String(localized: "today.workload.needed", defaultValue: "Time needed", bundle: CoreL10n.bundle))
        if let total = estimate.minutes { duration(total, partial: estimate.missing != nil) }
        if let missing = estimate.missing { caption(missing) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("today.workload.needed")
    }

    private func available(_ window: LorvexCalmToday.WorkWindow) -> some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        heading(
          "calendar",
          String(localized: "today.workload.available", defaultValue: "Time available", bundle: CoreL10n.bundle))
        duration(window.availableMinutes)
        caption(lorvexClockRangeLabel(startMinutes: window.hours.lowerBound, endMinutes: window.hours.upperBound))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("today.workload.available")
    }

    private func heading(_ symbol: String, _ text: String) -> some View {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: symbol)
          .font(LorvexDesign.Typography.secondaryText)
          .accessibilityHidden(true)
          .foregroundStyle(LorvexDesign.Palette.accent)
        caption(text)
      }
    }

    private func caption(_ value: String) -> some View {
      Text(verbatim: value)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    }

    private func duration(_ total: Int, partial: Bool = false) -> some View {
      Text(verbatim: LorvexDurationFormat.minutes(total) + (partial ? "+" : ""))
        .monospacedDigit()
        .accessibilityLabel(Text(verbatim: LorvexDurationFormat.minutes(total, style: .spoken)))
    }
  }

  private struct TodayWorkloadRow: View {
    let item: LorvexCalmToday.Item
    let nowMinutes: Int?
    let missingEstimate: String
    let delegated: String
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
      Button(action: open) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              details
              amount
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          } else {
            details
            Spacer(minLength: 0)
            amount
              .layoutPriority(1)
          }
          Image(systemName: "chevron.forward")
            .font(.caption.weight(.medium))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .padding(LorvexDesign.Spacing.s)
        #if os(iOS)
          .frame(minHeight: 44)
        #endif
        .background(
          hovering ? LorvexDesign.Palette.hoverFill : .clear,
          in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(LorvexTileButtonStyle())
      .onHover { hovering = $0 }
      .accessibilityIdentifier("today.workload.task.\(item.id)")
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var handedOff: Bool { item.task.delegation?.state == .assistant }

    private var details: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(verbatim: item.task.title)
          .font(LorvexDesign.Typography.primaryText)
        if let time = item.time {
          Text(verbatim: lorvexClockRangeLabel(startMinutes: time.lowerBound, endMinutes: time.upperBound))
            .monospacedDigit()
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        }
        if handedOff {
          HStack(spacing: LorvexDesign.Spacing.xs) {
            Image(systemName: "sparkles").accessibilityHidden(true)
            Text(verbatim: delegated)
          }
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
      .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var amount: some View {
      if let minutes = item.workMinutes(nowMinutes: nowMinutes) {
        Text(verbatim: LorvexDurationFormat.minutes(minutes))
          .monospacedDigit()
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .accessibilityLabel(Text(verbatim: LorvexDurationFormat.minutes(minutes, style: .spoken)))
      } else if !handedOff {
        Text(verbatim: missingEstimate)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      }
    }
  }
#endif
