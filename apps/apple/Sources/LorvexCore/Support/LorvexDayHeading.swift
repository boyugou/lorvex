import SwiftUI

extension EnvironmentValues {
  /// Title emphasis travels with the row, including its native navigation link.
  @Entry public var lorvexFeaturedTask = false
}

#if os(macOS) || os(iOS)
  /// The date and workload share one composition across phone, tablet and Mac.
  /// The illustration gets only the space the text left unused.
  public struct LorvexDayHeading: View {
    let date: String
    let page: LorvexCalmToday
    let facts: [String]
    let nowMinutes: Int?
    let missingEstimate: String
    let delegated: String
    let done: String
    let shortEvents: String?
    @State private var hovering = false
    let open: (LorvexTask.ID) -> Void
    @State private var showingWork = false
    #if os(iOS)
      @Environment(\.dynamicTypeSize) private var dynamicTypeSize
      @Environment(\.horizontalSizeClass) private var widthClass
      @State private var pendingTask: LorvexTask.ID?
    #endif

    public init(
      date: String, page: LorvexCalmToday, facts: [String], nowMinutes: Int?,
      missingEstimate: String, delegated: String, done: String, shortEvents: String? = nil,
      open: @escaping (LorvexTask.ID) -> Void
    ) {
      self.date = date
      self.page = page
      self.facts = facts
      self.nowMinutes = nowMinutes
      self.missingEstimate = missingEstimate
      self.delegated = delegated
      self.done = done
      self.shortEvents = shortEvents
      self.open = open
    }

    public var body: some View {
      heading
        .onChange(of: page.items.isEmpty) { _, empty in
          if empty {
            showingWork = false
            #if os(iOS)
              pendingTask = nil
            #endif
          }
        }
    }

    @ViewBuilder private var heading: some View {
      #if os(iOS)
        // The workload often fills a phone's entire width, even for a short date.
        VStack(alignment: .leading, spacing: page.items.isEmpty ? LorvexDesign.Spacing.sm : 0) {
          withLandscape { dateText }
          workload
        }
      #else
        withLandscape {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
            dateText
            workload
          }
        }
      #endif
    }

    private var dateText: some View {
      Text(date, serifVoice: .pageSentence)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("today.date")
    }

    @ViewBuilder private var workload: some View {
      if page.items.isEmpty {
        LorvexFactsLine(facts)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .accessibilityIdentifier("today.headline")
      } else {
        let headline = TodayWorkloadHeadline(facts: facts, hasMeetings: page.remainingMeetings > 0)
        let estimate = TodayWorkloadEstimate(page: page, missingEstimate: missingEstimate)
        // Keep one presentation anchor while task counts, available width and locale change.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.m) {
            summaryButton(headline, estimate)
            eventCount(headline)
          }.fixedSize()
          if headline.events != nil, let shortEvents {
            HStack(spacing: LorvexDesign.Spacing.m) {
              summaryButton(headline, estimate)
              eventCount(headline, compact: shortEvents)
            }.fixedSize()
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            summaryButton(headline, estimate)
            eventCount(headline)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        #if os(macOS)
          .font(.body)
          .popover(isPresented: $showingWork, arrowEdge: .bottom) {
            breakdown.frame(width: 358)
          }
        #else
          .font(LorvexDesign.Typography.secondaryText)
          .sheet(
            isPresented: $showingWork,
            onDismiss: {
              defer { pendingTask = nil }
              if let pendingTask, page.items.contains(where: { $0.id == pendingTask }) { open(pendingTask) }
            }
          ) {
            workSheet(title: headline.tasks)
          }
        #endif
        #if DEBUG
          .onAppear {
            if CommandLine.arguments.contains("-lorvexPreviewWorkload") { showingWork = true }
          }
        #endif
      }
    }

    #if os(iOS)
      @ViewBuilder private func workSheet(title: String) -> some View {
        if widthClass == .regular && !dynamicTypeSize.isAccessibilitySize {
          // A navigation stack reserves a full form even for a single task.
          VStack(spacing: 0) {
            HStack {
              Text(verbatim: title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
              Spacer()
              Button {
                showingWork = false
              } label: {
                Text(verbatim: done)
                  .frame(minWidth: 44, minHeight: 44)
                  .contentShape(Rectangle())
              }
            }
            .padding(.horizontal, LorvexDesign.Spacing.m)
            .padding(.top, LorvexDesign.Spacing.s)
            breakdown
          }
          .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        } else {
          NavigationStack {
            breakdown
              .navigationTitle(title)
              .navigationBarTitleDisplayMode(.inline)
              .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                  Button(done) { showingWork = false }
                }
              }
          }
          .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        }
      }
    #endif

    private var breakdown: some View {
      TodayWorkloadPanel(
        page: page, nowMinutes: nowMinutes, title: facts.first ?? "",
        missingEstimate: missingEstimate, delegated: delegated
      ) { id in
        #if os(macOS)
          showingWork = false
          open(id)
        #else
          pendingTask = id
          showingWork = false
        #endif
      }
    }

    private func summaryButton(_ headline: TodayWorkloadHeadline, _ estimate: TodayWorkloadEstimate) -> some View {
      let includesDuration = headline.work.count == 2
      let spoken = [headline.tasks] + (includesDuration ? estimate.spoken : [])
      let duration = includesDuration ? estimate.summary.map(lorvexUnbreakable) : nil
      let label = [headline.tasks, duration].compactMap { $0 }.joined(separator: " · ")
      return Button {
        showingWork = true
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.sm) {
          Image(systemName: "checklist")
            .foregroundStyle(LorvexDesign.Palette.accent)
          Text(verbatim: label)
            .fixedSize(horizontal: false, vertical: true)
            .fontWeight(.medium)
            .multilineTextAlignment(.leading)
          Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        }
        #if os(iOS)
          .frame(minHeight: 44)
        #else
          .padding(.vertical, LorvexDesign.Spacing.xs)
        #endif
        .background {
          if hovering {
            RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
              .fill(LorvexDesign.Palette.hoverFill)
              #if os(macOS)
                .padding(.horizontal, -LorvexDesign.Spacing.sm)
              #endif
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(LorvexTileButtonStyle())
      .onHover { hovering = $0 }
      .accessibilityLabel(Text(verbatim: ListFormatter.localizedString(byJoining: spoken)))
      .accessibilityIdentifier("today.workload")
    }

    @ViewBuilder private func eventCount(_ headline: TodayWorkloadHeadline, compact: String? = nil) -> some View {
      if let events = headline.events {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
          Image(systemName: "calendar").accessibilityHidden(true)
          Text(verbatim: compact ?? events).accessibilityLabel(Text(verbatim: events))
        }
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("today.headline.events")
      }
    }

    private func withLandscape<Content: View>(@ViewBuilder content: () -> Content) -> some View {
      HStack(spacing: 0) {
        content()
          .fixedSize(horizontal: false, vertical: true)
          .layoutPriority(1)
        Color.clear
          .frame(maxWidth: .infinity)
          .overlay {
            if let nowMinutes {
              LorvexDayLandscape(minutes: nowMinutes)
                .padding(.leading, LorvexDesign.Spacing.s)
            }
          }
          .accessibilityHidden(true)
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }
#endif

/// A small ink landscape in the margin. Its light follows the product clock.
/// All coordinates are in the illustration's 180 × 68 design space.
public struct LorvexDayLandscape: View {
  private let minutes: Int

  public init(minutes: Int) { self.minutes = minutes }

  /// The evening journal shares Today's landscape at rest, including when
  /// the entry is read on a different morning.
  public static var night: Self { Self(minutes: 0) }
  @Environment(\.colorScheme) private var scheme

  public var body: some View {
    Canvas { context, size in
      let scale = min(1, size.width / 180, size.height / 68)
      guard scale >= 0.4 else { return }
      context.translateBy(x: size.width - 180 * scale, y: (size.height - 68 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      let sky = LorvexDesign.Palette.Sky.self
      let night = minutes < 360 || minutes >= 1200
      let ink = scheme == .dark ? sky.mist : sky.ridge
      let sun = night ? sky.moon : (minutes < 660 || minutes >= 1020 ? sky.dusk : sky.gold)
      let x: CGFloat = night ? 111 : 66 + CGFloat(minutes - 360) / 14
      let y: CGFloat = night ? 19 : 18 + pow((x - 96) / 8, 2)
      let disk = CGRect(x: x - 13, y: y - 13, width: 26, height: 26)
      context.fill(Path(ellipseIn: disk.insetBy(dx: -6, dy: -6)), with: .color(sun.opacity(0.13)))
      context.fill(Path(ellipseIn: disk), with: .color(sun))
      if night {
        for (x, y) in [(58, 14), (73, 22), (133, 9), (148, 19)] {
          context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(ink))
        }
      } else {
        for (x, y) in [(39, 23), (50, 16)] {
          var bird = Path()
          bird.move(to: CGPoint(x: x, y: y))
          bird.addRelativeArc(
            center: CGPoint(x: x, y: y + 5), radius: 5,
            startAngle: .degrees(-90), delta: .degrees(63))
          bird.addQuadCurve(to: CGPoint(x: x + 10, y: y - 1), control: CGPoint(x: x + 6, y: y - 1))
          context.stroke(bird, with: .color(ink), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
      }

      // Receding slopes leave an inlet for the reflected light.
      func ridge(_ points: [CGPoint], opacity: Double) {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        context.fill(path, with: .color(ink.opacity(opacity)))
      }
      ridge(
        [
          .init(x: 20, y: 47), .init(x: 69, y: 29), .init(x: 95, y: 41),
          .init(x: 136, y: 22), .init(x: 174, y: 47),
        ], opacity: 0.22)
      ridge(
        [
          .init(x: 6, y: 47), .init(x: 45, y: 33), .init(x: 60, y: 38),
          .init(x: 75, y: 36), .init(x: 112, y: 47),
        ], opacity: 0.49)
      ridge(
        [
          .init(x: 100, y: 47), .init(x: 135, y: 35), .init(x: 145, y: 36),
          .init(x: 157, y: 31), .init(x: 179, y: 47),
        ], opacity: 0.77)
      for (i, length) in [31, 19, 9].enumerated() {
        let rect = CGRect(x: x - CGFloat(length) / 2, y: CGFloat(50 + i * 5), width: CGFloat(length), height: 2)
        context.fill(Path(ellipseIn: rect), with: .color(sun.opacity(0.83)))
      }
      for (x, y, width) in [(23, 50, 38), (42, 55, 15), (131, 51, 31), (126, 56, 15)] {
        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: 2)), with: .color(ink.opacity(0.35)))
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
