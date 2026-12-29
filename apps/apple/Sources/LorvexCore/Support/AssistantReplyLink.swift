#if os(macOS) || os(iOS)
  import SwiftUI

  /// One answer goes straight to its task. For several, choose by task and
  /// list name. The result itself and Mark as Read stay in the inspector.
  public struct AssistantReplyLink: View {
    private let page: TaskPageResult
    private let lists: [LorvexList]
    private let core: any LorvexCoreServicing
    private let label: String
    private let loadMore: String
    private let retry: String
    private let open: (LorvexTask) -> Void
    @State private var choosing = false

    public init(
      page: TaskPageResult, lists: [LorvexList], core: any LorvexCoreServicing,
      label: String, loadMore: String, retry: String, open: @escaping (LorvexTask) -> Void
    ) {
      self.page = page
      self.lists = lists
      self.core = core
      self.label = label
      self.loadMore = loadMore
      self.retry = retry
      self.open = open
    }

    public var body: some View {
      if let first = page.tasks.first {
        Button {
          if page.totalMatching == 1 { open(first) } else { choosing = true }
        } label: {
          entry(first)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tasks.assistantReplies")
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: page.totalMatching == 1 ? first.title : page.totalMatching.formatted()))
        .help(page.totalMatching == 1 ? first.title : label)
        .popover(isPresented: $choosing) {
          ReplyChooser(page: page, lists: lists, core: core, label: label, loadMore: loadMore, retry: retry) { task in
            choosing = false
            open(task)
          }
        }
      }
    }

    private var count: some View {
      Text(verbatim: page.totalMatching.formatted())
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium).monospacedDigit())
        .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .padding(.horizontal, LorvexDesign.Spacing.xs)
        .padding(.vertical, LorvexDesign.Spacing.xxs)
        .background(LorvexDesign.Palette.insetFill, in: Capsule())
        .fixedSize()
    }

    private func entry(_ task: LorvexTask) -> some View {
      #if os(macOS)
        HStack(spacing: LorvexDesign.Spacing.xs) {
          Image(systemName: "bubble.left")
          ViewThatFits(in: .horizontal) {
            Text(verbatim: label).fixedSize()
            Color.clear.frame(width: 0, height: 0)
          }
          if page.totalMatching > 1 {
            count
            Image(systemName: "chevron.down").font(.caption)
          }
        }
        .font(LorvexDesign.Typography.secondaryText.weight(.medium))
        .foregroundStyle(.tint)
        .frame(minHeight: 28)
        .contentShape(Rectangle())
      #else
        HStack(spacing: LorvexDesign.Spacing.m) {
          Image(systemName: "bubble.left").foregroundStyle(.tint)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
              Text(verbatim: label)
              if page.totalMatching > 1 { count }
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(.tint)
            Text(userContent: task.title)
              .font(LorvexDesign.Typography.secondaryText.weight(.medium))
              .lineLimitUnlessAccessibilitySize(2)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      #endif
    }
  }

  private struct ReplyChooser: View {
    let page: TaskPageResult
    let lists: [LorvexList]
    let core: any LorvexCoreServicing
    let label: String
    let loadMore: String
    let retry: String
    let open: (LorvexTask) -> Void

    @State private var extra: [LorvexTask] = []
    @State private var next: Int?
    @State private var request: Int?
    @State private var failed = false

    // A refresh can move a task back to the first page before onChange
    // clears the extra rows. Never give List two rows with the same ID.
    private var rows: [LorvexTask] {
      var known = Set(page.tasks.map(\.id))
      return page.tasks + extra.filter { known.insert($0.id).inserted }
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: label).font(.headline).padding()
        Divider()
        List {
          ForEach(rows, id: \.id) { task in
            Button {
              open(task)
            } label: {
              VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
                Text(userContent: task.title).lineLimitUnlessAccessibilitySize(3)
                if let list = lists.first(where: { $0.id == task.listID }) {
                  Text(userContent: list.displayName).font(.caption).foregroundStyle(.secondary)
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.vertical, LorvexDesign.Spacing.xs)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
          if let next {
            if request != nil {
              ProgressView().controlSize(.small)
            } else {
              Button(failed ? retry : loadMore) { request = next }
            }
          }
        }
        .listStyle(.plain)
      }
      #if os(macOS)
        .frame(width: 320, height: min(420, 72 + 58 * CGFloat(page.totalMatching)))
      #else
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
      #endif
      .onChange(of: page, initial: true) { _, first in
        extra = []
        next = first.nextOffset
        request = nil
        failed = false
      }
      .task(id: request) {
        guard let offset = request, !Task.isCancelled else { return }
        guard !DatabaseSuspension.isSuspended else { request = nil; return }
        let more = try? await core.listTasks(query: .assistantReplies(offset: offset))
        guard !Task.isCancelled, request == offset else { return }
        request = nil
        failed = more == nil
        if let more {
          extra.append(contentsOf: more.tasks)
          next = more.nextOffset
        }
      }
    }
  }
#endif
