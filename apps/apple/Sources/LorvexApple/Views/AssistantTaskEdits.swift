import LorvexCore
import SwiftUI

/// The recorded assistant edits of one task, the newest opened for review.
/// ``AssistantActivityView`` lists what assistants did to everything.
struct AssistantTaskEdits: View {
  let store: AppStore
  let taskID: String
  @Environment(\.dismiss) private var dismiss
  @State private var entries: [AIChangelogEntry]?
  @State private var selected: String?
  @State private var failed = false
  @State private var saving = false
  @State private var reload = 0

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary).accessibilityHidden(true)
        Text(AssistantEditCopy.title).font(LorvexDesign.Typography.sectionHeader)
        Spacer()
        Button {
          reload += 1
        } label: {
          Label(
            String(
              localized: "app.command.refresh", defaultValue: "Refresh", table: "Localizable",
              bundle: LorvexL10n.bundle), systemImage: "arrow.clockwise")
        }
        .labelStyle(.iconOnly)
        Button(String(localized: "common.done", defaultValue: "Done", table: "Localizable", bundle: LorvexL10n.bundle))
        {
          dismiss()
        }
        .keyboardShortcut(.cancelAction)
      }
      .padding(LorvexDesign.Spacing.l)
      Divider()
      Group {
        if let entries, !entries.isEmpty {
          LorvexScrollView {
            VStack(alignment: .leading, spacing: 0) {
              ForEach(entries) { entry in
                if entry.id != entries.first?.id { Divider() }
                row(entry).padding(.vertical, LorvexDesign.Spacing.m)
              }
            }
            .padding(.horizontal, LorvexDesign.Spacing.l)
          }
        } else if failed {
          Text(AssistantEditCopy.unavailable)
        } else if entries != nil {
          Text(AssistantEditCopy.empty).foregroundStyle(.secondary)
        } else {
          ProgressView()
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(width: 570, height: 480)
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .task(id: reload) {
      selected = nil
      entries = nil
      failed = false
      do {
        let page = try await store.core.recentAssistantTaskEdits(taskID: taskID)
        if !Task.isCancelled {
          entries = page
          selected = page.first?.id
        }
      } catch {
        if !Task.isCancelled { failed = true }
      }
    }
  }

  private func row(_ entry: AIChangelogEntry) -> some View {
    let expanded = selected == entry.id
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      Button {
        lorvexAnimated(LorvexDesign.Motion.quick) { selected = expanded ? nil : entry.id }
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Image(systemName: expanded ? "chevron.down" : "chevron.forward")
            .imageScale(.small).foregroundStyle(.secondary).frame(width: 12).accessibilityHidden(true)
          Text(userContent: entry.entityTitle ?? AssistantEditCopy.unavailable)
            .font(LorvexDesign.Typography.primaryEmphasis).lineLimit(expanded ? nil : 2)
          Spacer(minLength: 0)
          if let stamp = entry.timestamp, let date = TaskReminderDateTime.instant(from: stamp) {
            Text(LorvexDateFormatters.dayAndClockTime(date))
              .font(LorvexDesign.Typography.secondaryText).foregroundStyle(.secondary)
              .fixedSize()
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("assistant.edit.disclosure")
      if expanded {
        AssistantEditReview(store: store, entryID: entry.id, isSaving: $saving) { task in
          entries = entries?.map { entry in
            var updated = entry
            updated.entityTitle = task.title
            return updated
          }
        }
        .id(entry.id)
      }
    }
  }
}
