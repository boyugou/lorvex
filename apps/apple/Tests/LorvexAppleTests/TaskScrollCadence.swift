#if os(macOS)
  import AppKit
  import QuartzCore
  import Testing

  /// Drive the offscreen task fixture on display callbacks. A sleep after
  /// layout can coalesce with another timer and hide the real cost of starting
  /// the next step late. The screen supplies the clock only. This measures
  /// work on the main actor, not frame presentation or hardware gestures.
  @MainActor
  final class TaskScrollCadence: NSObject {
    private struct Step {
      let work: Double
      let interval: Double
      let budget: Double
      let overran: Bool
      let origin: CGFloat
      let travel: CGFloat
    }

    private var advance: ((CADisplayLink) -> Void)?

    @objc private func tick(_ link: CADisplayLink) { advance?(link) }

    func measure(_ scroll: NSScrollView, name: String, delta: Int, steps: Int, pauseMidway: Bool) async throws {
      let screen = try #require(NSScreen.main)
      let window = try #require(scroll.window)
      let clip = scroll.contentView
      let rate = Float(screen.maximumFramesPerSecond)
      let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
      if rate > 0 {
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
      }
      let count = steps * 2
      var samples: [Step] = []
      samples.reserveCapacity(count)
      // Compare starting cold, resuming on fresh rows and changing direction
      // without stopping. Each half needs at least four distinct steps.
      let pauses = pauseMidway && steps >= 8
      let halfway = steps / 2
      var resumeAt: CFTimeInterval = 0
      var warmup = 18
      var last = CACurrentMediaTime()
      defer {
        link.invalidate()
        advance = nil
      }

      await withCheckedContinuation { finished in
        // A sleeping display may never tick. End that run as a failed
        // measurement instead of hanging the suite or reporting zero cost.
        let timeout = Task { @MainActor [weak self] in
          try? await Task.sleep(for: .seconds(20))
          guard !Task.isCancelled, let self, self.advance != nil else { return }
          self.advance = nil
          finished.resume()
        }
        advance = { [weak self] link in
          let start = CACurrentMediaTime()
          defer { last = start }
          if warmup > 0 {
            warmup -= 1
            return
          }
          // Keep ticking while idle. The intentional pause must not count
          // as one slow callback or as a sequence of cheap scroll steps.
          guard start >= resumeAt else { return }
          let before = clip.bounds.minY
          let dy = CGFloat(samples.count < steps ? delta : -delta)
          clip.scroll(to: CGPoint(x: clip.bounds.minX, y: max(0, before + dy)))
          scroll.reflectScrolledClipView(clip)
          window.displayIfNeeded()
          let end = CACurrentMediaTime()
          samples.append(
            Step(
              work: (end - start) * 1000, interval: (start - last) * 1000,
              budget: (link.targetTimestamp - link.timestamp) * 1000,
              overran: end > link.targetTimestamp, origin: before, travel: clip.bounds.minY - before))
          if pauses, samples.count == halfway || samples.count == steps + halfway {
            resumeAt = end + 0.6
          }
          if samples.count == count {
            self?.advance = nil
            timeout.cancel()
            finished.resume()
          }
        }
        link.add(to: .main, forMode: .common)
      }

      try #require(samples.count == count, "Display clock stopped during \(name)")
      // Reject a no-op, a run resting against the end stop, or a reversal
      // that never moved back. Lazy stacks can refine their estimated height.
      let distance = CGFloat(delta * steps)
      try #require(samples.prefix(steps).map(\.travel).reduce(0, +) >= distance * 0.8)
      try #require(samples.suffix(steps).map(\.travel).reduce(0, +) <= -distance * 0.8)
      let budget = samples.map(\.budget).sorted()[steps]
      try #require(budget > 0)
      let work = samples.map(\.work).sorted()
      let average = work.reduce(0, +) / Double(count)
      let start = samples.prefix(4).map(\.work)
      let late = samples.filter { $0.interval > 1.5 * budget }.count
      let overruns = samples.filter(\.overran).count
      func ms(_ value: Double) -> String { String(format: "%.2f", value) }
      if steps >= 8 {
        let phases = [
          ("start", 0), (pauses ? "resumeDown" : "movingDown", halfway),
          ("reverse", steps), (pauses ? "resumeUp" : "movingUp", steps + halfway),
        ]
        for (phase, offset) in phases {
          let group = samples[offset..<(offset + 4)]
          let sign: CGFloat = offset < steps ? 1 : -1
          try #require(group.allSatisfy { $0.travel * sign > 0 }, "No travel at \(phase) in \(name)")
          let mean = group.map(\.work).reduce(0, +) / Double(group.count)
          print(
            "[SCROLL-START] surface=\(name) delta=\(delta) phase=\(phase)"
              + " origin=\(samples[offset].origin) workMs=\(group.map { ms($0.work) }.joined(separator: ","))"
              + " mean4=\(ms(mean)) overTarget=\(group.filter(\.overran).count)")
        }
      }
      print(
        "[SCROLL-CLOCK] surface=\(name) delta=\(delta) steps=\(count) period=\(ms(budget))"
          + " mean=\(ms(average)) first4=\(ms(start.reduce(0, +) / Double(start.count))) work95=\(ms(work[count * 95 / 100]))"
          + " overTarget=\(overruns) lateCallbacks=\(late)")
    }
  }
#endif
