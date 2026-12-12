#if DEBUG
  import AppKit
  import QuartzCore
  import os

  /// Dev/QA only: records, between ``begin(in:)`` and ``end(scenario:)``, when each
  /// frame of a window's display arrived and how long the main thread worked
  /// without a rest, and reports both for each step the driver marks
  /// (``LorvexUIPreview/runFrameProbeIfRequested(store:)``).
  ///
  /// Two measures, because they answer different questions:
  ///
  /// - **Frames.** A display link's callback runs on the main thread once per
  ///   frame the system offers the window. Two callbacks more than one and a
  ///   half frame intervals apart mean a frame the main thread could not
  ///   serve, so an animation running then skipped it. The interval is the
  ///   one the callbacks kept during the run (their median gap), because the
  ///   system can offer a window fewer frames than its display's fastest
  ///   rate. The link stops while the window is covered or off screen, so a
  ///   run whose window was not visible when it began or when it ended
  ///   reports `visible=0`.
  /// - **Busy main thread.** Two run-loop observers time each stretch of work
  ///   the main thread does between two waits for events. The first runs
  ///   before every other observer when the thread wakes and the second after
  ///   every other one before it sleeps, so a stretch includes the layout,
  ///   drawing and Core Animation commit that AppKit runs in its own
  ///   before-waiting observers. A stretch longer than one frame interval
  ///   held a frame back whatever the display did.
  ///
  /// A step's figures cover ``stepWindow`` after its mark, or the time until
  /// the next mark when that is shorter.
  @MainActor
  final class DebugFrameProbe: NSObject {
    /// How long after its mark a step is measured: long enough for the
    /// animation the step starts to settle and for the reloads that follow a
    /// write.
    static let stepWindow: CFTimeInterval = 0.7

    private var link: CADisplayLink?
    private var observers: [CFRunLoopObserver] = []
    private weak var window: NSWindow?
    private var refreshInterval: CFTimeInterval = 1.0 / 60
    private var busySince: CFTimeInterval?
    private var stretches: [(start: CFTimeInterval, end: CFTimeInterval)] = []
    private var frames: [CFTimeInterval] = []
    private var steps: [(name: String, start: CFTimeInterval)] = []
    private var wasVisibleAtStart = false

    /// Whether the window is on screen and not fully covered, so its display
    /// link is running.
    var isWindowVisible: Bool {
      window?.occlusionState.contains(.visible) ?? false
    }

    func begin(in window: NSWindow) {
      self.window = window
      wasVisibleAtStart = isWindowVisible
      let rate = Float(window.screen?.maximumFramesPerSecond ?? 60)
      refreshInterval = 1 / CFTimeInterval(rate)
      let link = window.displayLink(target: self, selector: #selector(tick(_:)))
      link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
      link.add(to: .main, forMode: .common)
      self.link = link

      // The observers run on the main thread, in the main run loop, so they
      // are already on the main actor.
      observe(.afterWaiting, order: .min) { probe, now in probe.busySince = now }
      observe(.beforeWaiting, order: .max) { probe, now in probe.closeStretch(at: now) }
      busySince = CACurrentMediaTime()
    }

    /// Starts a step: what the driver does next is measured under `name`.
    ///
    /// The step is also a point of interest, so a recording made with
    /// Instruments while the probe runs can be read step by step.
    func mark(_ name: String) {
      steps.append((name, CACurrentMediaTime()))
      Self.signposter.emitEvent("frameprobe.step", "\(name, privacy: .public)")
    }

    private static let signposter = OSSignposter(subsystem: "com.lorvex.apple", category: .pointsOfInterest)

    /// Stops measuring and returns one line per step, then one for the whole
    /// run:
    /// `FRAMEPROBE|<scenario>|<step>|response_ms=…|busy_ms=…|worst_busy_ms=…|long_busy=…|frames=…|late_frames=…|worst_frame_ms=…|hz=…|visible=<0|1>`.
    ///
    /// `response_ms` is how long the main thread kept working after the mark
    /// before it first rested: the step's own change, laid out and committed.
    /// `busy_ms` is all main-thread work in the step, `worst_busy_ms` its
    /// longest stretch, and `long_busy` the stretches longer than one frame
    /// interval. `frames` counts the display callbacks in the step,
    /// `late_frames` the gaps between two callbacks longer than one and a half
    /// intervals, and `worst_frame_ms` the longest gap; a gap counts when any
    /// part of it falls in the step, so one that outlasts the step is still
    /// the step's. `hz` is the rate the callbacks kept during the run.
    /// `visible` is 0 when the window was covered at either end of the run,
    /// which leaves the frame figures meaningless.
    func end(scenario: String) -> [String] {
      let finishedAt = CACurrentMediaTime()
      link?.invalidate()
      link = nil
      for observer in observers {
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
      }
      observers = []
      closeStretch(at: finishedAt)
      let visible = wasVisibleAtStart && isWindowVisible

      var lines: [String] = []
      for (index, step) in steps.enumerated() {
        let next = index + 1 < steps.count ? steps[index + 1].start : finishedAt
        let until = min(step.start + Self.stepWindow, next)
        lines.append(line(scenario: scenario, step: step.name, from: step.start, to: until, visible: visible))
      }
      if let first = steps.first {
        lines.append(line(scenario: scenario, step: "total", from: first.start, to: finishedAt, visible: visible))
      }
      return lines
    }

    private func observe(
      _ activity: CFRunLoopActivity, order: CFIndex,
      _ body: @escaping @MainActor (DebugFrameProbe, CFTimeInterval) -> Void
    ) {
      let observer = CFRunLoopObserverCreateWithHandler(nil, activity.rawValue, true, order) {
        [weak self] _, _ in
        let now = CACurrentMediaTime()
        MainActor.assumeIsolated {
          guard let self else { return }
          body(self, now)
        }
      }
      CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
      if let observer { observers.append(observer) }
    }

    private func closeStretch(at now: CFTimeInterval) {
      guard let since = busySince else { return }
      busySince = nil
      stretches.append((since, now))
    }

    @objc private func tick(_ link: CADisplayLink) {
      frames.append(link.timestamp)
    }

    /// The gap the display link kept between two frames: the median of the
    /// gaps it recorded, or the display's fastest rate when it recorded too
    /// few to tell.
    private var frameInterval: CFTimeInterval {
      let gaps = zip(frames.dropFirst(), frames).map { $0 - $1 }.sorted()
      guard gaps.count >= 8 else { return refreshInterval }
      return gaps[gaps.count / 2]
    }

    private func line(
      scenario: String, step: String, from start: CFTimeInterval, to end: CFTimeInterval, visible: Bool
    ) -> String {
      let interval = frameInterval
      var response: CFTimeInterval = 0
      var busy: CFTimeInterval = 0
      var worstBusy: CFTimeInterval = 0
      var longBusy = 0
      for stretch in stretches where stretch.end > start && stretch.start < end {
        let overlap = min(stretch.end, end) - max(stretch.start, start)
        busy += overlap
        worstBusy = max(worstBusy, overlap)
        if overlap > interval { longBusy += 1 }
        if stretch.start <= start { response = stretch.end - start }
      }
      var frameCount = 0
      var lateFrames = 0
      var worstFrame: CFTimeInterval = 0
      var previous: CFTimeInterval?
      for frame in frames {
        defer { previous = frame }
        if frame >= start, frame <= end { frameCount += 1 }
        guard let previous, previous < end, frame > start else { continue }
        let gap = frame - previous
        worstFrame = max(worstFrame, gap)
        // Half an interval of slack absorbs timer jitter; anything later is a
        // missed refresh.
        if gap > interval * 1.5 { lateFrames += 1 }
      }
      return String(
        format:
          "FRAMEPROBE|%@|%@|response_ms=%.1f|busy_ms=%.1f|worst_busy_ms=%.1f|long_busy=%d|frames=%d|late_frames=%d|worst_frame_ms=%.1f|hz=%.0f|visible=%d",
        scenario, step, response * 1000, busy * 1000, worstBusy * 1000, longBusy,
        frameCount, lateFrames, worstFrame * 1000, 1 / interval, visible ? 1 : 0)
    }
  }
#endif
