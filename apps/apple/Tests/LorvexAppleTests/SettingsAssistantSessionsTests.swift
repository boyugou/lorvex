#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple
  @testable import LorvexMCPHost

  @MainActor
  @Test(.timeLimit(.minutes(3)))
  func openAssistantSettingsRereadsAfterFailureAndHandshake() async throws {
    let core = try makeInMemoryCore()
    let recorder = AssistantActivityRecorder(service: core)

    @MainActor final class Reader {
      var unavailable = false
    }
    enum Read: Equatable, Sendable {
      case loaded([String]), failed
    }
    let reader = Reader()
    let (reads, observed) = AsyncStream<Read>.makeStream()
    defer { observed.finish() }
    let host = NSHostingView(
      rootView: Form {
        SettingsAssistantSessionsSection {
          if await reader.unavailable {
            observed.yield(.failed)
            throw CocoaError(.fileReadUnknown)
          }
          let sessions = try await core.loadAssistantSessions()
          observed.yield(.loaded(sessions.map(\.clientName)))
          return sessions
        }
      }.formStyle(.grouped))
    let window = NSWindow(
      contentRect: NSRect(x: -20_000, y: -20_000, width: 640, height: 300),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }

    func observedRead(_ expected: Read) async -> Bool {
      for await read in reads where read == expected { return true }
      return false
    }

    host.layoutSubtreeIfNeeded()
    // Wait for the actual hosted read. Parallel tests can occupy the main
    // actor for longer than a short polling deadline.
    try #require(await observedRead(.loaded([])))
    reader.unavailable = true
    AssistantSessionChanges.post()
    try #require(await observedRead(.failed))
    reader.unavailable = false
    await recorder.clientDidInitialize(name: "test-client", title: "Test Client", version: "1")
    #expect(await observedRead(.loaded(["test-client"])))
  }
#endif
