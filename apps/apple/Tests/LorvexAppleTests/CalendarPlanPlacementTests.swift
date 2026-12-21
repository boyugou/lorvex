#if os(macOS)
  import AppKit
  import Testing
  @testable import LorvexApple

  struct CalendarPlanPlacementTests {
    @Test func inspectorCanCoverOnlyAMatchingTrailingRail() {
      func covers(_ width: CGFloat, beside: CGFloat) -> Bool {
        MainWindowLayout.WorkspaceWidths(
          withoutInspector: width, settled: beside, besideInspector: beside
        ).coversPlanRail(height: 760, mode: .week)
      }
      #expect(covers(1_208, beside: 888))
      #expect(covers(1_208, beside: 887))
      #expect(!covers(1_208, beside: 828))  // resized inspector
      #expect(!covers(848, beside: 528))  // rail below the grid
      #expect(!covers(848, beside: 760))  // exchanging the sidebar
    }

    @Test func navigationMovesOnlyWhenTheCompactButtonsCannotFit() {
      #expect(!WorkspacePeriodNavigationMetrics.needsHeader(available: nil))
      #expect(!WorkspacePeriodNavigationMetrics.needsHeader(available: 128))
      #expect(WorkspacePeriodNavigationMetrics.needsHeader(available: 127))
    }

    @Test func portraitKeepsTheWeekAndMonthAtFullWidth() {
      let space = CGSize(width: 668, height: 1048)
      for mode in [CalendarPresentationMode.week, .month, .day] {
        let plan = CalendarPlanPlacement.resolve(in: space, mode: mode)
        #expect(plan == .bottom(height: 262))
        #expect(plan.panelSize(visible: true).width == nil)
        #expect(plan.panelSize(visible: false).height == 0)
      }
    }

    @Test func sideBySideWhenThereIsRoom() {
      for size in [CGSize(width: 948, height: 668), CGSize(width: 1208, height: 1048)] {
        let plan = CalendarPlanPlacement.resolve(in: size, mode: .week)
        #expect(plan == .trailing)
        #expect(plan.panelSize(visible: true).width == MainWindowLayoutMetrics.inspectorIdealWidth)
        #expect(plan.panelSize(visible: false).width == 0)
      }
      let tablet = CGSize(width: 848, height: 1048)
      #expect(CalendarPlanPlacement.resolve(in: tablet, mode: .day) == .trailing)
      #expect(CalendarPlanPlacement.resolve(in: tablet, mode: .week).isBottom)
    }

    @Test func listLeavesTheMonthRoomAndStopsGrowingOnTallDisplays() {
      for height in stride(from: 320, through: 2200, by: 8) {
        let plan = CalendarPlanPlacement.resolve(in: CGSize(width: 680, height: height), mode: .month)
        switch plan {
        case .trailing: #expect(height < 592)
        case .bottom(let list):
          #expect((192...320).contains(list))
          #expect(CGFloat(height) - list >= 400)
        }
      }
    }

    @Test func aNarrowToolbarKeepsTheDateInTheHeader() {
      #expect(!WorkspacePeriodNavigationMetrics.showsDateText(available: 200))
      #expect(WorkspacePeriodNavigationMetrics.showsDateText(available: 280))
    }

    #if DEBUG
      @Test func simulatedWidthIsOptionalAndFinite() {
        #expect(LorvexUIPreview.screenLimit(["-uiPreviewScreenWidth", "900"]) == 900)
        for value in ["", "nan", "inf", "0", "-8"] {
          #expect(LorvexUIPreview.screenLimit(["-uiPreviewScreenWidth", value]) == nil)
        }
      }
    #endif
  }
#endif
