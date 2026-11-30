#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple
  @testable import LorvexMCPHost

  @MainActor
  @Test func openAssistantSettingsRereadsAfterFailureAndHandshake() async throws {
    let core = try makeInMemoryCore()
    let recorder = AssistantActivityRecorder(service: core)

    @MainActor final class Reader {
      var unavailable = false
      var sawFailure = false
      var lastRead: [String]?
    }
    let reader = Reader()
    let host = NSHostingView(rootView: Form {
      SettingsAssistantSessionsSection {
        if await reader.unavailable {
          await MainActor.run { reader.sawFailure = true }
          throw CocoaError(.fileReadUnknown)
        }
        let sessions = try await core.loadAssistantSessions()
        await MainActor.run { reader.lastRead = sessions.map(\.clientName) }
        return sessions
      }
    }.formStyle(.grouped))
    let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 640, height: 300),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }

    func eventually(_ condition: () -> Bool) async -> Bool {
      let deadline = ContinuousClock.now + .seconds(3)
      while ContinuousClock.now < deadline {
        if condition() { return true }
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(25))
      }
      return condition()
    }

    #expect(await eventually { reader.lastRead == [] })
    reader.unavailable = true
    AssistantSessionChanges.post()
    #expect(await eventually { reader.sawFailure })
    reader.unavailable = false
    await recorder.clientDidInitialize(name: "test-client", title: "Test Client", version: "1")
    #expect(await eventually { reader.lastRead == ["test-client"] })
  }
#endif
