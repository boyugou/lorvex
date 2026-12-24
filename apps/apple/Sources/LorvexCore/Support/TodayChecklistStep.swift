import SwiftUI

/// Only the next open step needs space on Today. Keep a local receipt for
/// this card's last check, so Undo never targets another device's change.
public struct TodayChecklistStep: View {
  let task: LorvexTask
  let checklist: String
  let undo: String
  let change: @MainActor (TaskChecklistItem) async -> TaskChecklistItem?
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var checked: TaskChecklistItem?
  @State private var saving = false
  @State private var lastCheck: ContinuousClock.Instant?

  public init(
    task: LorvexTask, checklist: String, undo: String,
    change: @escaping @MainActor (TaskChecklistItem) async -> TaskChecklistItem?
  ) {
    self.task = task
    self.checklist = checklist
    self.undo = undo
    self.change = change
  }

  public var body: some View {
    let next = TodayWorkCue.nextStep(in: task)
    let receipt = checked.flatMap { task.checklistItems.contains($0) ? $0 : nil }
    if let step = next ?? receipt {
      HStack(spacing: LorvexDesign.Spacing.s) {
        if next != nil {
          Button {
            toggle(step)
          } label: {
            stepLabel(step)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text(verbatim: checklist + ", " + step.text))
          .accessibilityValue(Text(verbatim: progress))
          .accessibilityIdentifier("today.work.nextStep")
        } else {
          stepLabel(step)
        }
        if let receipt {
          Button {
            toggle(receipt)
          } label: {
            Image(systemName: "arrow.uturn.backward")
              .frame(width: target, height: target)
              .contentShape(Rectangle())
          }
          .buttonStyle(.borderless)
          .help(undo)
          .accessibilityLabel(Text(verbatim: undo))
          .accessibilityValue(Text(userContent: receipt.text))
          .accessibilityIdentifier("today.work.undoStep")
        }
      }
      .disabled(saving)
    }
  }

  private var progress: String {
    TaskChecklistProgress(items: task.checklistItems).fraction
  }

  private var target: CGFloat {
    #if os(macOS)
      28
    #else
      44
    #endif
  }

  private func stepLabel(_ step: TaskChecklistItem) -> some View {
    let done = step.completedAt != nil
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.xs))
      : AnyLayout(HStackLayout(spacing: LorvexDesign.Spacing.s))
    return HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: done ? "checkmark.square.fill" : "square")
        .imageScale(.large)
        .foregroundStyle(done ? LorvexDesign.Palette.done : Color.accentColor)
      layout {
        Text(userContent: step.text)
          .foregroundStyle(done ? Color.secondary : Color.primary)
          .strikethrough(done)
          .multilineTextAlignment(.leading)
          .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
        // After the final step the task row shows the total alongside its other facts.
        if !done {
          Text(verbatim: progress).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }
      }
    }
    .frame(minHeight: target)
    .contentShape(Rectangle())
  }

  private func toggle(_ step: TaskChecklistItem) {
    guard !saving else { return }
    if step.completedAt == nil {
      // A double click can otherwise land on the next step at the same location.
      if let lastCheck, lastCheck.duration(to: .now) < .milliseconds(500) { return }
      lastCheck = .now
    }
    saving = true
    Task {
      let result = await change(step)
      checked = result?.completedAt == nil ? nil : result
      saving = false
    }
  }
}
