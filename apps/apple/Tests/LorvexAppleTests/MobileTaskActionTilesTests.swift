import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("Task detail action tiles")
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

  @Test("each status shows only the actions it allows, and a resolved task shows none")
  func tilesPerStatus() {
    #expect(MobileTaskActionSection.tiles(for: .open) == [.start, .deferTask, .someday])
    #expect(MobileTaskActionSection.tiles(for: .inProgress) == [.pause, .deferTask])
    #expect(MobileTaskActionSection.tiles(for: .someday) == [.complete, .deferTask])
    #expect(MobileTaskActionSection.tiles(for: .completed).isEmpty)
    #expect(MobileTaskActionSection.tiles(for: .cancelled).isEmpty)
  }

  @Test("a name has its tile's share of the row, less the grid spacing and the tile's padding")
  func labelTextWidth() {
    // Four tiles across 370pt: (370 − 3 × 8) / 4 − 2 × 4.
    #expect(MobileTaskActionLabelFit.textWidth(rowWidth: 370, columns: 4) == 78.5)
    #expect(MobileTaskActionLabelFit.textWidth(rowWidth: 0, columns: 4) == 0)
  }

  @Test("the names keep their size while every word fits, and shrink together when one does not")
  func labelScale() {
    let english = ["Start", "Defer", "Someday", "Cancel"]
    #expect(MobileTaskActionLabelFit.scale(titles: english, size: 13, width: 78.5) == 1)
    // "Когда-нибудь" is one word wider than a phone's tile, so the whole row
    // shrinks to the size at which it fits.
    let russian = ["Начать", "Отложить", "Когда-нибудь", "Отменить"]
    let scale = MobileTaskActionLabelFit.scale(titles: russian, size: 13, width: 78.5)
    #expect(scale < 1)
    #expect(scale > MobileTaskActionLabelFit.minimumScale)
    // A name of several words wraps between them, so only its widest word
    // has to fit.
    #expect(MobileTaskActionLabelFit.scale(titles: ["إلغاء المهمة"], size: 13, width: 60) == 1)
    // An unmeasured row keeps the full size, and no row goes below the floor.
    #expect(MobileTaskActionLabelFit.scale(titles: russian, size: 13, width: 0) == 1)
    #expect(
      MobileTaskActionLabelFit.scale(titles: russian, size: 13, width: 20)
        == MobileTaskActionLabelFit.minimumScale)
  }

  @Test("a name wraps only when it has several words and is wider than its tile")
  func labelWrapping() {
    let english = ["Start", "Defer", "Someday", "Cancel"]
    #expect(!MobileTaskActionLabelFit.wraps(titles: english, size: 13, width: 78.5))
    // "Cancelar tarea" is two words wider than a phone's tile, so it takes a
    // second line; a wide enough tile keeps it on one.
    let spanish = ["Iniciar", "Aplazar", "Algún día", "Cancelar tarea"]
    #expect(MobileTaskActionLabelFit.wraps(titles: spanish, size: 13, width: 78.5))
    #expect(!MobileTaskActionLabelFit.wraps(titles: spanish, size: 13, width: 140))
    // One long word never wraps, and an unmeasured row reports no wrap.
    #expect(!MobileTaskActionLabelFit.wraps(titles: ["Когда-нибудь"], size: 13, width: 40))
    #expect(!MobileTaskActionLabelFit.wraps(titles: spanish, size: 13, width: 0))
  }

  @Test("two lines of a name are twice the height of one, and grow with the size")
  func labelHeight() {
    let one = MobileTaskActionLabelFit.height(lines: 1, size: 13)
    let two = MobileTaskActionLabelFit.height(lines: 2, size: 13)
    // Typed, so the comparison stays between two CGFloats: `one + one` would
    // otherwise be inferred as a Double inside `#expect`.
    let doubled: CGFloat = one + one
    #expect(one > 13)
    #expect(two == doubled)
    #expect(MobileTaskActionLabelFit.height(lines: 2, size: 20) > two)
  }

  @Test("a tile's symbol row scales with the text, so the symbol cannot spill over its name")
  func symbolRowScalesWithTheText() throws {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/LorvexMobile/MobileTaskActionViews.swift")
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.contains("@ScaledMetric(relativeTo: .body) private var symbolHeight: CGFloat = 22"))
    #expect(text.contains(".frame(height: symbolHeight)"))
    #expect(!text.contains(".frame(height: 22)"))
  }
}
