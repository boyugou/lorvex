import LorvexCore
import SwiftUI

/// A read can only unlock Start for the task, dependency list and workspace
/// revision that requested it. A missing result differs from an empty result.
struct TaskDependencyResolution {
  struct Key: Hashable {
    let taskID: LorvexTask.ID
    let dependsOn: [LorvexTask.ID]
    let revision: UInt64
  }

  let key: Key
  let tasks: [LorvexTask]

  func tasks(for request: Key) -> [LorvexTask]? {
    request == key ? tasks : nil
  }
}

/// The tasks a task waits on under "Waits On", one task row per task: its
/// completion circle, which checks the blocker off like every task row's, its
/// title, and whether it has been started and when it is due
/// (``LorvexTaskFact/dependency(_:words:now:timeZone:)``), opening that task's detail. Whether a blocker
/// is done or on its way is a glance away, finishing it a tap away, and its
/// detail a tap away. The section hides when the task waits on nothing; the
/// property sentence above then offers "+ Waits on".
///
/// The hosting detail resolves these rows and Start together, even when
/// this section is off screen. Completing a task advances the store revision.
struct MobileTaskDependenciesSection: View {
  let task: LorvexTask
  let resolvedDependencies: [LorvexTask]?
  /// Completes a dependency. When absent (previews), the circle is the task's
  /// status glyph alone.
  var completeDependency: ((LorvexTask) async -> Void)?
  /// Whether a mutation of that dependency is in flight, which disables its
  /// circle.
  var isDependencyMutating: (LorvexTask.ID) -> Bool = { _ in false }

  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  var body: some View {
    if !task.dependsOn.isEmpty {
      Section {
        ForEach(task.dependsOn, id: \.self) { id in
          if let dependency = resolvedDependencies?.first(where: { $0.id == id }) {
            if let completeDependency {
              HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
                MobileTaskCompletionCircle(
                  task: dependency, isMutating: isDependencyMutating(dependency.id)
                ) {
                  await completeDependency(dependency)
                }
                dependencyLink(dependency)
              }
            } else {
              dependencyLink(dependency)
            }
          } else {
            // A placeholder until the titles resolve, so a raw ID never shows
            // for a task that still exists; a dangling ID (its task no longer
            // exists) then reads as the raw ID, matching the edit surface's
            // picker rows, and opens nothing.
            Text(id)
              .foregroundStyle(.secondary)
              .redacted(reason: resolvedDependencies == nil ? .placeholder : [])
          }
        }
      } header: {
        Text(
          String(
            localized: "task_detail.waits_on", defaultValue: "Waits On",
            table: "Localizable", bundle: MobileL10n.bundle)
        )
        .foregroundStyle(Color.primary.opacity(0.72))
      }
    }
  }

  /// The row's title and facts, opening the dependency's detail. Without a
  /// completion circle beside it, the status glyph leads the title instead,
  /// on its first line as on a task row.
  private func dependencyLink(_ dependency: LorvexTask) -> some View {
    NavigationLink(value: MobileRoute.task(dependency.id)) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
        if completeDependency == nil {
          LorvexTaskStatusCircle(task: dependency)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(userContent: dependency.title)
            .foregroundStyle(dependency.status.isResolved ? .secondary : .primary)
          LorvexTaskFactsLine(
            LorvexTaskFact.dependency(dependency, words: MobileTaskDisplayText.facts, timeZone: productTimeZone)
          )
          .accessibilityHidden(true)
        }
      }
      .padding(.top, completeDependency == nil ? 0 : LorvexDesign.Spacing.xs)
    }
    .accessibilityValue(taskDependencyAccessibilityValue(dependency, timeZone: productTimeZone))
    .accessibilityIdentifier("task.detail.waitsOn.row")
  }
}
