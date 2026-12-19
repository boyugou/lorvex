import AppKit
import SwiftUI
import Testing
@testable import LorvexApple
@testable import LorvexCore

@MainActor
@Suite("Mac task row selection surface")
struct MacTaskRowSurfaceTests {
  private func bitmap<V: View>(_ view: V) throws -> NSBitmapImageRep {
    let renderer = ImageRenderer(content: view.frame(width: 440).padding(4).background(.white))
    renderer.scale = 1
    return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
  }

  private func rgb(_ image: NSBitmapImageRep, x: Int, y: Int) throws -> [CGFloat] {
    let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
    return [color.redComponent, color.greenComponent, color.blueComponent]
  }

  @Test("Selection covers both the task and its action, without nested fills", arguments: [false, true])
  func selectionIncludesAction(isFeatured: Bool) async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "Write a draft", notes: "")
    let store = AppStore(
      core: core, taskSearchIndexer: NoopTaskSearchIndexer(),
      widgetSnapshotPublisher: NoopWidgetSnapshotPublisher())
    let cue = TodayWorkCue(taskID: task.id, action: .start, upcoming: nil)
    func row() -> some View {
      TodayTaskRow(task: task, store: store, workCue: cue, isFeatured: isFeatured)
        .environment(\.colorScheme, .light)
    }
    let idle = try bitmap(row())
    store.selectedTaskID = task.id
    let selected = try bitmap(row())
    #expect(selected.pixelsHigh == idle.pixelsHigh)
    let top = try rgb(selected, x: 420, y: 20)
    let bottom = try rgb(selected, x: 420, y: selected.pixelsHigh - 14)
    #expect(zip(top, bottom).allSatisfy { abs($0 - $1) < 0.01 })
    let idleBottom = try rgb(idle, x: 420, y: idle.pixelsHigh - 14)
    #expect(zip(bottom, idleBottom).contains { abs($0 - $1) > 0.02 })
    // The blank gap beside the completion circle belongs to the same fill.
    let inner = try rgb(selected, x: 40, y: 20)
    #expect(zip(top, inner).allSatisfy { abs($0 - $1) < 0.01 })
  }

  @Test("A secondary batch selection remains visible above the featured card fill")
  func batchTintCoversCard() async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "Write a draft", notes: "")
    let store = AppStore(core: core)
    func row(selected: Bool) -> some View {
      WorkspaceSelectableTaskRow(
        task: task, store: store, selectionSurface: .today, isBatchSelected: selected,
        batchAccessibilityIdentifier: "test.batch", toggleBatchSelection: {}, openTask: {},
        style: .featured
      ) {
        Text("Action detail").padding(.bottom, LorvexDesign.Spacing.s)
      }
      .tint(LorvexDesign.Palette.accent)
    }
    let idle = try bitmap(row(selected: false))
    let batch = try bitmap(row(selected: true))
    let before = try rgb(idle, x: 420, y: idle.pixelsHigh - 14)
    let after = try rgb(batch, x: 420, y: batch.pixelsHigh - 14)
    #expect(zip(before, after).contains { abs($0 - $1) > 0.005 })
  }

  @Test("A task keeps its scheduled time when it moves below the Backlog fold")
  func backlogTime() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    var task = try await core.createTask(title: "Review the sketches", notes: "")
    task.plannedDate = PlannedDayBridge.storageDate(forLogicalDay: "2030-03-15")
    task.plannedTime = 545..<610
    task.estimatedMinutes = 25
    var snapshot = TodaySnapshot.empty
    snapshot.logicalDay = "2030-03-15"
    snapshot.tasks = [task]
    store.today = snapshot

    // Compare the last row without including the disclosure header.
    func rowPixels(backlog: Bool) throws -> [UInt8] {
      let image = try bitmap(
        VStack(spacing: 0) {
          if backlog {
            TaskFoldSection(
              isExpanded: .constant(true), title: "Backlog",
              tasks: [task], pagedSections: [.open], store: store, accessibilityIdentifier: "test.backlog")
          } else {
            TaskOpenRows(tasks: [task], store: store, showsLoadMore: false)
          }
        })
      let full = try #require(image.cgImage)
      let band = CGRect(x: 48, y: full.height - 43, width: 280, height: 39)
      let crop = try #require(full.cropping(to: band))
      var pixels = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
      try pixels.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: crop.width, height: crop.height,
            bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
      }
      return pixels
    }

    // Glyph antialiasing can round by one level between otherwise identical renders.
    // Apply the same threshold to the positive and negative controls.
    func changes(_ pixels: [UInt8], from reference: [UInt8]) throws -> Int {
      try #require(pixels.count == reference.count)
      return zip(pixels, reference).count { abs(Int($0.0) - Int($0.1)) > 1 }
    }

    let scheduled = try rowPixels(backlog: false)
    #expect(try changes(rowPixels(backlog: true), from: scheduled) == 0)
    snapshot.logicalDay = "2030-03-16"
    store.today = snapshot
    #expect(try changes(rowPixels(backlog: true), from: scheduled) == 0)
    snapshot.tasks[0].plannedTime = 660..<690
    store.today = snapshot
    #expect(try changes(rowPixels(backlog: false), from: scheduled) == 0)
    task.plannedTime = 660..<690
    let rescheduled = try rowPixels(backlog: true)
    #expect(try changes(rescheduled, from: scheduled) > 0)
    #expect(try changes(rowPixels(backlog: false), from: rescheduled) == 0)
    task.plannedTime = nil
    #expect(try changes(rowPixels(backlog: true), from: rescheduled) > 0)
  }

  @Test("Independent child controls regain focus effects inside a custom-ring row")
  func childFocusEffectIsRestored() async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "Write a draft", notes: "")
    let store = AppStore(core: core)
    var permitsFocusEffect: Bool?
    let row = WorkspaceSelectableTaskRow(
      task: task, store: store, selectionSurface: .today, isBatchSelected: false,
      batchAccessibilityIdentifier: "test.batch", toggleBatchSelection: {}, openTask: {}
    ) {
      FocusEffectProbe { permitsFocusEffect = $0 }
    }
    _ = try bitmap(row)
    #expect(permitsFocusEffect == true)
  }
}

private struct FocusEffectProbe: View {
  let report: (Bool) -> Void
  @Environment(\.isFocusEffectEnabled) private var isFocusEffectEnabled

  var body: some View {
    report(isFocusEffectEnabled)
    return Color.clear.frame(height: 20)
  }
}
