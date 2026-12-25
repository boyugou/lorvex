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

/// Existing links are edited here. Add Detail only offers fields that aren't on the page yet.
struct MobileTaskDependenciesSection: View {
  let task: LorvexTask
  let resolvedDependencies: [LorvexTask]?
  let lists: [LorvexList]
  let edit: () -> Void
  @Environment(\.dynamicTypeSize) private var typeSize
  let isMutating: Bool
  let toggleDependency: ((LorvexTask) async -> Void)?
  let isDependencyMutating: (LorvexTask.ID) -> Bool

  var body: some View {
    if !task.dependsOn.isEmpty {
      Section {
        ForEach(task.dependsOn, id: \.self) { id in
          if let dependency = resolvedDependencies?.first(where: { $0.id == id }) {
            row(dependency)
          } else if resolvedDependencies == nil {
            MobileSkeletonRows(count: 1)
          } else {
            Label(MobileSuggestionCopy.unavailable, systemImage: "circle.dashed")
              .foregroundStyle(.secondary)
          }
        }
      } header: {
        let title = MobileTaskFieldCopy.title(.waitsOn)
        let label = String(
          localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle)
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
          Text(title)
            .foregroundStyle(Color.primary.opacity(0.72))
          Spacer(minLength: 0)
          Button(action: edit) {
            Text(label)
              .font(.subheadline.weight(.medium))
              .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
              .contentShape(Rectangle())
          }
          .buttonStyle(.borderless)
          .padding(.vertical, typeSize.isAccessibilitySize ? 0 : -LorvexDesign.Spacing.s)
          .disabled(isMutating)
          .accessibilityLabel([label, title].joined(separator: ", "))
          .accessibilityIdentifier("task.detail.waitsOn.edit")
        }
        .textCase(nil)
      }
    }
  }

  private func row(_ dependency: LorvexTask) -> some View {
    let name = dependency.mobileListName(in: lists)
    return HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      if let toggleDependency {
        let toggle = { await toggleDependency(dependency) }
        MobileTaskCompletionCircle(
          task: dependency, isMutating: isDependencyMutating(dependency.id),
          complete: toggle, reopen: dependency.status == .completed ? toggle : nil, listName: name)
      } else {
        LorvexTaskStatusCircle(task: dependency)
          .accessibilityHidden(true)
      }
      NavigationLink(value: MobileRoute.task(dependency.id)) {
        MobileDependencySummary(task: dependency, listName: name)
          .padding(.top, toggleDependency == nil ? 0 : LorvexDesign.Spacing.xs)
      }
      .accessibilityIdentifier("task.detail.waitsOn.row")
    }
  }
}

/// Give a same-named task the same distinguishing details before and after it's picked.
struct MobileDependencySummary: View {
  let task: LorvexTask
  let listName: String?
  @Environment(\.lorvexProductTimeZone) private var timeZone

  var body: some View {
    let facts = LorvexTaskFact.dependency(task, words: MobileTaskDisplayText.facts, timeZone: timeZone)
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      Text(userContent: task.title)
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(task.status.isResolved ? .secondary : .primary)
      LorvexTaskFactsLine(facts + [listName.map(LorvexTaskFact.list)].compactMap { $0 })
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(task.title)
    .accessibilityValue(
      [taskDependencyAccessibilityValue(task, timeZone: timeZone), listName].compactMap { $0 }.joined(separator: ", "))
  }
}
