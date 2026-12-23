import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("Task detail work and planning actions")
@MainActor
struct MobileTaskActionTilesTests {
  @Test("An earlier dependency read cannot unlock another task, changed dependencies or a later revision")
  func resolutionIdentity() {
    typealias Key = TaskDependencyResolution.Key
    let key = Key(taskID: "trip", dependsOn: ["tickets"], revision: 15)
    let read = TaskDependencyResolution(key: key, tasks: [])
    #expect(read.tasks(for: key)?.isEmpty == true)
    #expect(read.tasks(for: Key(taskID: "other", dependsOn: ["tickets"], revision: 15)) == nil)
    #expect(read.tasks(for: Key(taskID: "trip", dependsOn: ["room"], revision: 15)) == nil)
    #expect(read.tasks(for: Key(taskID: "trip", dependsOn: ["tickets"], revision: 16)) == nil)
  }

  @Test("Open tasks offer work first, except when the assistant is handling them")
  func openTaskActions() {
    #expect(MobileTaskActionSection.choices(for: .open, handoff: nil) == [.start, .deferTask, .someday])
    #expect(MobileTaskActionSection.choices(for: .open, handoff: .assistantReplied) == [.start, .deferTask, .someday])
    #expect(MobileTaskActionSection.choices(for: .open, handoff: .withAssistant) == [.deferTask, .someday])
  }

  @Test("A handoff prevents a shortcut start but can never strand a running task")
  func shortcutsDuringHandoff() {
    #expect(MobileTaskWorkShortcut.resolve(status: .open, handoff: .withAssistant) == nil)
    #expect(MobileTaskWorkShortcut.resolve(status: .open, handoff: .assistantReplied) == .start)
    #expect(MobileTaskWorkShortcut.resolve(status: .open, handoff: nil) == .start)
    for marker: LorvexTaskDelegationMarker? in [nil, .withAssistant, .assistantReplied] {
      #expect(MobileTaskWorkShortcut.resolve(status: .inProgress, handoff: marker) == .pause)
      #expect(MobileTaskActionSection.choices(for: .inProgress, handoff: marker) == [.pause, .deferTask])
    }
  }

  @Test("Parked and closed work has no Start or Pause shortcut")
  func inactiveTasks() {
    #expect(MobileTaskActionSection.choices(for: .someday, handoff: nil) == [.moveToOpen, .deferTask])
    #expect(MobileTaskActionSection.choices(for: .completed, handoff: nil).isEmpty)
    #expect(MobileTaskActionSection.choices(for: .cancelled, handoff: nil).isEmpty)
    for status: LorvexTask.Status in [.someday, .completed, .cancelled] {
      #expect(MobileTaskWorkShortcut.resolve(status: status, handoff: nil) == nil)
    }
  }
}
