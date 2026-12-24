import Foundation
import SwiftUI
import Testing

@testable import LorvexMobile

/// Source-level guards for the decisions that keep the iPad layout in step with
/// the phone and legible in dark mode: one Today structure, Habits and Memory
/// reached from the Tasks home, destructive Settings buttons tinted whole, and
/// scheme-aware alpha on tinted progress tracks.
@Suite("Mobile regular-width parity")
struct MobileRegularLayoutParityTests {
  private var packageRoot: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private func mobileSource(_ path: String) throws -> String {
    try String(
      contentsOf: packageRoot.appending(path: "Sources/LorvexMobile/\(path)"), encoding: .utf8)
  }

  private func coreSource(_ path: String) throws -> String {
    try String(
      contentsOf: packageRoot.appending(path: "Sources/LorvexCore/\(path)"), encoding: .utf8)
  }

  @Test("The regular Today is the task list beside a standing schedule pane")
  func regularTodayIsTheTaskListBesideTheSchedule() throws {
    let today = try mobileSource("MobileStoreTodayView.swift")
    #expect(today.contains("MobileTodayScheduleList("))
    #expect(today.contains("today.schedulePane"))
    #expect(!today.contains("MobileStoreTodayRegularView"))

    let sheet = try mobileSource("MobileTodayScheduleSheet.swift")
    #expect(sheet.contains("struct MobileTodayScheduleList: View"))
    #expect(sheet.contains("MobileTodayScheduleList(\n        store: store"))

    #expect(!today.contains("static func todayTasks(from snapshot:"))

    let habitSection = try mobileSource("MobileStoreHabitSection.swift")
    #expect(habitSection.contains("\nstruct MobileHabitRow: View {"))
    #expect(!habitSection.contains("private struct MobileHabitRow"))
  }

  @Test("A phone on its side stands the brief beside the task list, each its own list")
  func sidewaysPhoneTodaySplitsTheBriefFromTheTasks() throws {
    let today = try mobileSource("MobileStoreTodayView.swift")
    #expect(today.contains("layout == .briefBesideTasks ? .tasks : .whole"))
    // Each list draws its own part: the ground section only without `.tasks`,
    // the rows only without `.brief`.
    let page = try mobileSource("MobileTodayPage.swift")
    #expect(page.contains("if portion != .tasks {"))
    #expect(page.contains("if portion != .brief {"))
  }

  @Test("Today reserves a readable task column at the current text size")
  func todayUsesAvailableWidth() {
    func layout(
      _ width: CGFloat, _ size: DynamicTypeSize, regular: Bool = true, compactHeight: Bool = false
    ) -> MobileTodayLayout {
      MobileTodayLayout.resolve(
        width: width, regularWidth: regular, compactHeight: compactHeight, typeSize: size)
    }
    #expect(layout(744, .large) == .single)
    #expect(layout(834, .large) == .scheduleBesideTasks)
    #expect(layout(834, .xxxLarge) == .single)
    #expect(layout(1133, .accessibility5) == .single)
    #expect(layout(780, .large, regular: false, compactHeight: true) == .briefBesideTasks)
    #expect(layout(640, .large, regular: false, compactHeight: true) == .single)
  }

  @Test("The time-of-day wash runs behind both Today panes, so it does not stop at the divider")
  func skyWashCoversBothTodayPanes() throws {
    let today = try mobileSource("MobileStoreTodayView.swift")
    // One draw for the list and one for the standing schedule pane.
    #expect(today.components(separatedBy: ".background(alignment: .top) { skyWash }").count == 3)
  }

  @Test("Today's date is drawn once")
  func todayDateIsDrawnOnce() throws {
    // Today opens with its own date line, so the bar draws no date subtitle.
    let root = try mobileSource("LorvexMobileStoreRootView.swift")
    let page = try mobileSource("MobileTodayPage.swift")
    #expect(!root.contains(".navigationSubtitle("))
    #expect(page.components(separatedBy: "logicalDay: store.logicalTodayString,").count == 2)
  }

  @Test("The first-load skeleton is shaped like Today: a header, then one untitled list")
  func firstLoadSkeletonMirrorsToday() throws {
    let source = try mobileSource("MobileSkeletonLoading.swift")
    let start = try #require(source.range(of: "struct MobileInitialWorkspaceSkeleton"))
    let rest = source[start.upperBound...]
    let skeleton = rest[..<(rest.range(of: "\nprivate struct ")?.lowerBound ?? rest.endIndex)]
    #expect(!skeleton.contains("today.section."))
    #expect(!skeleton.contains("Section(String("))
    #expect(skeleton.contains("MobileSkeletonRows(count: 4)"))
  }

  @Test("The Tasks home reaches Habits and Memory, which have no tab")
  func tasksHomeReachesHabitsAndMemory() throws {
    let home = try mobileSource("MobileStoreTasksHomeView.swift")
    #expect(home.contains("mobileTasks.habits"))
    #expect(home.contains("mobileTasks.memory"))
  }

  @Test("List action rows colour their icon and title together")
  func listActionRowsCarryTheSharedStyles() throws {
    // SwiftUI colours a row button's title from state it never applies to the
    // Label's icon: the destructive role reddens the title alone, and disabling
    // drops the title to the default text color while the icon stays accent. A
    // row that skips the shared style therefore renders in two colours.
    let style = try mobileSource("MobileListRowActionStyles.swift")
    #expect(style.contains("func mobileDestructiveRowStyle() -> some View"))
    #expect(style.contains("foregroundStyle(LorvexDesign.Palette.destructive)"))
    #expect(style.contains("func mobileAccentRowStyle() -> some View"))
    #expect(style.contains("foregroundStyle(LorvexDesign.Palette.accent)"))

    for file in [
      "MobileStoreLocalDataResetSection.swift", "MobileSettingsSections.swift",
      "MobileStoreEditCalendarEventSheet.swift",
    ] {
      #expect(try mobileSource(file).contains(".mobileDestructiveRowStyle()"), "\(file)")
    }
    // Rows that can be disabled: the export rows while no category is chosen
    // or a file is being prepared, Resume Sync while iCloud data is deleted.
    for file in ["MobileStoreDataExportSection.swift", "MobileSettingsSections.swift"] {
      #expect(try mobileSource(file).contains(".mobileAccentRowStyle()"), "\(file)")
    }

    // The secondary actions share a single foreground across the icon and
    // label. The work button has its own enabled and pressed states.
    let actions = try mobileSource("MobileTaskActionViews.swift")
    #expect(actions.contains(".modifier(ActionContrast())"))
    #expect(actions.contains(".buttonStyle(LorvexWorkButtonStyle())"))
    #expect(actions.contains(".foregroundStyle(isEnabled ? Color.primary : Color.secondary)"))
    #expect(actions.contains(".buttonStyle(LorvexTileButtonStyle())"))
  }

  @Test("Erasing data names its scope and reserves the icon column for progress")
  func eraseProgressNamesTheDestination() throws {
    // An overlay covered the last word on a phone. Use the Label's icon
    // column so the status can occupy several lines without covering it.
    let sheet = try mobileSource("MobileDestructiveConfirmationSheet.swift")
    let component = try #require(sheet.range(of: "struct MobileErasureProgress"))
    let progress = sheet[component.upperBound...]
    let icon = try #require(progress.range(of: "icon:"))
    #expect(progress[..<icon.lowerBound].contains("Text(message)"))
    #expect(progress[icon.upperBound...].contains("ProgressView()"))
    #expect(progress.contains(".accessibilityLabel(message)"))
    for (file, key) in [
      ("MobileStoreLocalDataResetSection.swift", "settings.reset_device.progress"),
      ("MobileSettingsSections.swift", "settings.sync.delete_cloud.progress"),
    ] {
      let source = try mobileSource(file)
      let status = try #require(source.range(of: "MobileErasureProgress("))
      let action = try #require(source[status.upperBound...].range(of: "Button(role: .destructive)"))
      #expect(source[status.upperBound..<action.lowerBound].contains(key), "\(file)")
    }
  }

  @Test("Tinted tracks and muted glyphs follow the color scheme")
  func tintedTracksFollowTheColorScheme() throws {
    let palette = try coreSource("Support/LorvexDesignSystem.swift")
    #expect(palette.contains("func trackOpacity(for colorScheme: ColorScheme) -> Double"))

    let chart = try mobileSource("MobileHabitVisualizationSection.swift")
    let sharedBar = try coreSource("Support/LorvexProgressBar.swift")
    for source in [chart, sharedBar] {
      #expect(source.contains("LorvexDesign.Palette.trackOpacity(for: colorScheme)"))
      #expect(!source.contains("tint.opacity(0.18)"))
      #expect(!source.contains("tint.opacity(0.16)"))
    }

    // The check-in ring's track is the whole control until something is logged,
    // so it is neutral: a tinted wash vanishes for deep hues on a dark card and
    // for every hue on a light one.
    let ring = try mobileSource("MobileProgressRing.swift")
    #expect(ring.contains(".stroke(.tertiary, lineWidth: lineWidth)"))
    #expect(!ring.contains("tint.opacity("))

  }

  @Test("The compact milestone line drops parts instead of truncating")
  func milestoneLineNeverTruncatesItsLabels() throws {
    let milestone = try mobileSource("MobileHabitMilestoneProgressView.swift")
    #expect(milestone.contains("ViewThatFits(in: .horizontal)"))
    // The bar belongs to the detail style alone. Sizing one from the width the
    // compact row's text left over showed it on some catalog rows and not the
    // next, which reads as a glitch rather than as a difference in the data.
    #expect(milestone.components(separatedBy: "LorvexProgressBar(").count == 2)
  }
}
