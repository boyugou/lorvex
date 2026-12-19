import LorvexCore
import SwiftUI

/// Use the same compact actions as Tasks, with a second row at larger sizes.
struct MobileHabitBatchActionBar: View {
  let selected: [LorvexHabit]
  let count: String
  let canComplete: Bool
  let canReset: Bool
  let isMutating: Bool
  let complete: () -> Void
  let reset: () -> Void
  let delete: () -> Void
  let clear: () -> Void

  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var isConfirmingDelete = false

  var body: some View {
    Group {
      if typeSize >= .xxLarge {
        VStack(spacing: 0) {
          HStack { progress }
          Divider()
          HStack { selection }
        }
      } else {
        HStack(alignment: .top, spacing: 0) {
          progress
          selection
        }
      }
    }
    .buttonStyle(.plain)
    .disabled(isMutating)
    .frame(maxWidth: 560)
    .frame(maxWidth: .infinity)
    .padding(.top, LorvexDesign.Spacing.xs)
    .background(.bar)
    .overlay(alignment: .top) { Divider() }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("mobileHabits.batchActionBar")
  }

  @ViewBuilder private var progress: some View {
    Button(action: complete) {
      MobileBatchLabel(
        label: Text(
          LocalizedStringResource(
            "habits.batch.complete", defaultValue: "Complete", table: "Localizable", bundle: MobileL10n.bundle)),
        systemImage: "checkmark.circle.fill")
    }
    .foregroundStyle(canComplete ? LorvexDesign.Palette.taskMetadataTint(LorvexDesign.Palette.done) : Color.secondary)
    .disabled(!canComplete)

    Button(action: reset) {
      MobileBatchLabel(
        label: Text(
          LocalizedStringResource(
            "habits.batch.reset", defaultValue: "Reset", table: "Localizable", bundle: MobileL10n.bundle)),
        systemImage: "arrow.counterclockwise")
    }
    .foregroundStyle(canReset ? LorvexDesign.Palette.taskMetadataTint(.accentColor) : Color.secondary)
    .disabled(!canReset)
  }

  @ViewBuilder private var selection: some View {
    Button(action: clear) {
      MobileBatchLabel(
        label: Text(
          LocalizedStringResource(
            "common.clear", defaultValue: "Clear", table: "Localizable", bundle: MobileL10n.bundle)),
        systemImage: "xmark.circle")
    }
    Button(role: .destructive) {
      isConfirmingDelete = true
    } label: {
      MobileBatchLabel(
        label: Text(
          LocalizedStringResource(
            "habits.batch.delete", defaultValue: "Delete", table: "Localizable", bundle: MobileL10n.bundle)),
        systemImage: "trash")
    }
    .foregroundStyle(LorvexDesign.Palette.destructive)
    .mobileDeleteConfirmation(
      isPresented: $isConfirmingDelete,
      title: selected.count == 1 ? MobileHabitDeleteCopy.title(for: selected[0]) : MobileHabitDeleteCopy.batchTitle,
      message: mobileBatchDeleteMessage(MobileHabitDeleteCopy.message, titles: selected.map(\.name), count: count),
      delete: delete
    )
  }
}
