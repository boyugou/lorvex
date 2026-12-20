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

  struct TodayWorkloadPanel: View {
    let page: LorvexCalmToday
    let nowMinutes: Int?
    let title: String
    let missingEstimate: String
    let delegated: String
    let open: (LorvexTask.ID) -> Void

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        #if os(macOS)
          HStack {
            Text(verbatim: title).font(LorvexDesign.Typography.primaryEmphasis)
            Spacer()
            if let total = page.workMinutes { totalText(total).font(LorvexDesign.Typography.primaryEmphasis) }
          }
          .padding(LorvexDesign.Spacing.m)
          Divider()
        #endif
        LorvexScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            #if os(iOS)
              if let total = page.workMinutes {
                totalText(total)
                  .padding(.horizontal, LorvexDesign.Spacing.s)
                  .font(LorvexDesign.Typography.sectionHeader)
                  .padding(.bottom, LorvexDesign.Spacing.sm)
              }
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
        #if os(macOS)
          .frame(maxHeight: 380)
          .fixedSize(horizontal: false, vertical: true)
        #endif
      }
    }

    private func totalText(_ total: Int) -> some View {
      HStack(spacing: LorvexDesign.Spacing.sm) {
        Image(systemName: "clock").accessibilityHidden(true)
        Text(verbatim: LorvexDurationFormat.hoursAndMinutes(total))
          .monospacedDigit()
          .accessibilityLabel(Text(verbatim: LorvexDurationFormat.hoursAndMinutes(total, style: .spoken)))
      }
      .foregroundStyle(LorvexDesign.Palette.accent)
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
        Text(verbatim: LorvexDurationFormat.hoursAndMinutes(minutes))
          .monospacedDigit()
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .accessibilityLabel(Text(verbatim: LorvexDurationFormat.hoursAndMinutes(minutes, style: .spoken)))
      } else if !handedOff {
        Text(verbatim: missingEstimate)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      }
    }
  }
#endif
