import LorvexCore
import SwiftUI

struct AssistantTaskEdits: View {
  let store: AppStore
  let taskID: String?
  @Environment(\.dismiss) private var dismiss
  @State private var entries: [AIChangelogEntry]?
  @State private var selected: String?
  @State private var preview: AssistantTaskEdit?
  @State private var result: UndoAIChangeResult?
  @State private var problem: String?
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
        } else if let problem {
          Text(problem)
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
      preview = nil
      result = nil
      entries = nil
      problem = nil
      do {
        let page = try await store.core.recentAssistantTaskEdits(taskID: taskID)
        if !Task.isCancelled {
          entries = page
          if taskID != nil { selected = page.first?.id }
        }
      } catch {
        if !Task.isCancelled { problem = Self.unavailable }
      }
    }
    .task(id: selected) {
      guard let selected else { return }
      do {
        let edit = try await store.core.previewAssistantEdit(id: selected)
        if !Task.isCancelled { preview = edit }
      } catch {
        if !Task.isCancelled { problem = Self.unavailable }
      }
    }
  }

  private static var unavailable: String {
    String(
      localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  private func row(_ entry: AIChangelogEntry) -> some View {
    let expanded = selected == entry.id
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      Button {
        preview = nil
        problem = nil
        result = nil
        lorvexAnimated(LorvexDesign.Motion.quick) { selected = expanded ? nil : entry.id }
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Image(systemName: expanded ? "chevron.down" : "chevron.forward")
            .imageScale(.small).foregroundStyle(.secondary).frame(width: 12).accessibilityHidden(true)
          Text(userContent: entry.entityTitle ?? Self.unavailable)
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
        if let problem {
          Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
        } else if let preview, preview.id == entry.id {
          AssistantEditComparison(edit: preview, result: result) { selection in
            guard !saving else { return }
            saving = true
            Task { await restore(preview, fields: selection) }
          }
          .id(preview.id)
        } else {
          ProgressView().controlSize(.small)
        }
      }
    }
  }

  private func restore(_ edit: AssistantTaskEdit, fields: Set<String>) async {
    defer { saving = false }
    do {
      guard !(store.selectedTaskID == edit.current.id && store.selectedTaskHasUnsavedEditorState),
        let outcome = try await store.core.undoAssistantEdit(edit, fields: fields), !outcome.reverted.isEmpty
      else { problem = AssistantEditCopy.stale; return }
      result = outcome
      entries = entries?.map { entry in
        var updated = entry
        if updated.entityId == edit.current.id { updated.entityTitle = outcome.task?.title }
        return updated
      }
      await store.refreshLocalSurfaces()
      Task { await store.runCloudSyncCycle() }
    } catch {
      problem = String(
        localized: "notification.action.failed", defaultValue: "Couldn’t perform that action.",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }
}
