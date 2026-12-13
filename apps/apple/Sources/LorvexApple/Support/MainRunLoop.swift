import CoreFoundation

enum MainRunLoop {
  /// Runs `work` in the main run loop turn after the one in which Core
  /// Animation next commits, which is when what the current turn changed has
  /// been handed over to be drawn.
  ///
  /// Core Animation commits in a run loop observer of its own, before the run
  /// loop waits. This adds an observer that runs after it, and starts `work`
  /// from there as a task, which the run loop picks up as its next turn. A
  /// block put on the main queue directly can run before that commit, and a
  /// timer can too.
  @MainActor
  static func afterNextCommit(_ work: @escaping @MainActor @Sendable () -> Void) {
    let observer = CFRunLoopObserverCreateWithHandler(
      kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max
    ) { _, _ in
      Task { @MainActor in work() }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    // An observer added while the run loop is already about to wait is first
    // called on the turn after, which this makes the run loop take now.
    CFRunLoopWakeUp(CFRunLoopGetMain())
  }
}
