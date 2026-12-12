#if DEBUG
  import AppKit
  import LorvexCore
  import SwiftUI

  extension LorvexUIPreview {
    @MainActor static var responseRail: Binding<Bool>?

    /// Measure main-thread work and the largest interval between main-queue
    /// samples. The latter includes scheduling delay and is not a frame time.
    @MainActor
    static func previewResponse(window: NSWindow, store: AppStore) async {
      let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Measuring workspace interactions")
      defer { ProcessInfo.processInfo.endActivity(activity) }
      try? await Task.sleep(for: .seconds(2))
      print("PREVIEW_WINDOW \(window.windowNumber) tasks=\(store.today.tasks.count)")
      fflush(stdout)
      let clock = ContinuousClock()
      var last = clock.now
      var longest = Duration.zero
      let timer = DispatchSource.makeTimerSource(queue: .main)
      timer.schedule(deadline: .now(), repeating: .milliseconds(4), leeway: .milliseconds(1))
      timer.setEventHandler {
        let now = clock.now
        longest = max(longest, now - last)
        last = now
      }
      timer.resume()
      defer { timer.cancel() }

      func measure(_ name: String, _ action: @MainActor () async -> Void) async {
        let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        last = clock.now
        longest = .zero
        await action()
        try? await Task.sleep(for: .milliseconds(650))
        let cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart) / 1e6
        let gap = max(longest, clock.now - last)
        print("MEASURE \(name) cpu=\(Int(cpu)) gap=\(Int(gap / .milliseconds(1)))")
        fflush(stdout)
      }

      for _ in 0..<6 {
        await measure("idle") {}
        await measure("calendar") { store.navigateToWorkspace(.calendar) }
        await measure("rail-open") { responseRail?.wrappedValue = true }
        guard store.calendarStorage.unplanned.isShown else { print("Missing open panel"); exit(1) }
        await measure("rail-close") { responseRail?.wrappedValue = false }
        guard !store.calendarStorage.unplanned.isShown else { print("Panel stayed open"); exit(1) }
        await measure("tasks") { store.navigateToWorkspace(.tasks) }
        await measure("reviews") { store.navigateToWorkspace(.reviews) }
        await measure("habits") { store.navigateToWorkspace(.habits) }
        await measure("today") { store.navigateToWorkspace(.today) }
        guard let task = store.today.tasks.first(where: { $0.status.isActionable && $0.recurrence == nil })
        else { print("Missing sample task"); exit(1) }
        await measure("complete") { await store.toggleTaskCompletion(task) }
        guard let done = try? await store.core.loadTask(id: task.id), done.status == .completed
        else { print("Task did not complete"); exit(1) }
        await measure("reopen") { await store.toggleTaskCompletion(done) }
        guard store.today.tasks.contains(where: { $0.id == task.id && $0.status.isActionable })
        else { print("Task did not return to Today"); exit(1) }
      }

      // Keep the list size identical across the navigation trials. Only grow
      // the sample day after those trials, through Today’s Quick Add action.
      for index in 1...6 {
        let title = "Draft sample note \(index)"
        await measure("add") {
          guard await store.createInlineTask(title, destination: .today) else {
            print("Quick Add failed")
            exit(1)
          }
        }
        guard store.today.tasks.contains(where: { $0.title == title })
        else { print("New task missing from Today"); exit(1) }
      }
    }
  }
#endif
