import SwiftUI

/// The review's finished tasks. The summary supplies a short preview. Expanding
/// reads only that period's finished rows and keeps each task's normal detail action.
public struct LorvexReviewMovedList: View {
  public struct Expansion {
    let period: ReviewCompletedPeriod
    let revision: UInt64
    let core: any LorvexReviewServicing
    let onError: @MainActor (Error) async -> Void

    public init(
      period: ReviewCompletedPeriod, revision: UInt64, core: any LorvexReviewServicing,
      onError: @escaping @MainActor (Error) async -> Void
    ) {
      self.period = period
      self.revision = revision
      self.core = core
      self.onError = onError
    }
  }

  private struct ReadKey: Equatable {
    let revision: UInt64
    let preview: [ReviewTaskSummary]
    let hidden: Int
  }

  @State private var expanded = false
  @State private var loaded: [ReviewTaskSummary]?
  private let expansion: Expansion?
  private let label: String
  private let tasks: [ReviewTaskSummary]
  private let hiddenCount: Int
  private let moreLine: (Int) -> String
  private let openTask: ((String) -> Void)?
  private let identifier: String

  /// - Parameters:
  ///   - label: the section's label.
  ///   - tasks: the finished tasks to list.
  ///   - hiddenCount: how many finished tasks the page's count includes
  ///     beyond `tasks`; zero or less shows no count line.
  ///   - moreLine: the count line for a positive `hiddenCount` ("2 more").
  ///   - identifier: the accessibility identifier of the section.
  ///   - openTask: opens the selected task by ID when the list is interactive.
  public init(
    label: String, tasks: [ReviewTaskSummary], hiddenCount: Int,
    moreLine: @escaping (Int) -> String, identifier: String, expansion: Expansion? = nil,
    openTask: ((String) -> Void)? = nil
  ) {
    self.expansion = expansion
    self.openTask = openTask
    self.label = label
    self.tasks = tasks
    self.hiddenCount = hiddenCount
    self.moreLine = moreLine
    self.identifier = identifier
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      LorvexPageLabel(label)
      LazyVStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        ForEach(expanded && hiddenCount > 0 ? loaded ?? tasks : tasks) { task in row(task) }
      }
      if hiddenCount > 0 {
        if expansion != nil {
          Button {
            if expanded { loaded = nil }
            expanded.toggle()
          } label: {
            HStack(spacing: LorvexDesign.Spacing.xs) {
              if expanded && loaded == nil { ProgressView().controlSize(.small) }
              Label(
                expanded ? ReviewPlanCopy.less : moreLine(hiddenCount),
                systemImage: expanded ? "chevron.up" : "chevron.down")
            }
            .padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))
            .contentShape(Rectangle())
          }
          .buttonStyle(.borderless)
          .accessibilityIdentifier("\(identifier).more")
        } else {
          Text(moreLine(hiddenCount))
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("\(identifier).more")
        }
      }
    }
    .task(id: readKey) {
      guard readKey != nil, let expansion else { return }
      do {
        let rows = try await expansion.core.loadCompletedReviewTasks(in: expansion.period)
        guard !Task.isCancelled else { return }
        loaded = rows
      } catch {
        guard !Task.isCancelled else { return }
        expanded = false
        loaded = nil
        await expansion.onError(error)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier)
  }

  private var readKey: ReadKey? {
    guard expanded, hiddenCount > 0, let expansion else { return nil }
    return ReadKey(revision: expansion.revision, preview: tasks, hidden: hiddenCount)
  }

  @ViewBuilder
  private func row(_ task: ReviewTaskSummary) -> some View {
    if let openTask {
      Button {
        openTask(task.id)
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          taskLabel(task)
          Spacer(minLength: 0)
          Image(systemName: "chevron.forward")
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
        .padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))
        .contentShape(Rectangle())
      }
      .buttonStyle(LorvexTileButtonStyle())
      .accessibilityIdentifier("\(identifier).\(task.id)")
    } else {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) { taskLabel(task) }
    }
  }

  @ViewBuilder
  private func taskLabel(_ task: ReviewTaskSummary) -> some View {
    Image(systemName: "checkmark.circle.fill")
      .foregroundStyle(LorvexDesign.Palette.done)
      .accessibilityHidden(true)
    Text(userContent: task.title)
      .font(LorvexDesign.Typography.primaryText)
      .multilineTextAlignment(.leading)
      .lineLimitUnlessAccessibilitySize(2)
  }
}
