import SwiftUI
import Testing

@testable import LorvexMobile

// Four items can form one, two or four columns. Use the longest label
// in the current language and type size, including its formatted count.
@Test(arguments: [
  (width: CGFloat(370), ideal: CGFloat(156), columns: 2),
  (width: CGFloat(520), ideal: CGFloat(151), columns: 2),
  (width: CGFloat(718), ideal: CGFloat(170), columns: 4),
  (width: CGFloat(758), ideal: CGFloat(185), columns: 4),
  (width: CGFloat(758), ideal: CGFloat(190), columns: 2),
  (width: CGFloat(340), ideal: CGFloat(174), columns: 1),
  (width: CGFloat(300), ideal: CGFloat(114), columns: 2),
  (width: CGFloat(299), ideal: CGFloat(114), columns: 1),
  (width: CGFloat(0), ideal: CGFloat(156), columns: 1),
])
func tasksHomeGridFillsItsRowsEvenly(width: CGFloat, ideal: CGFloat, columns: Int) {
  #expect(MobileStoreTasksHomeView.smartGridColumnCount(width: width, itemCount: 4, idealWidth: ideal) == columns)
}

@MainActor
@Test("Loading counts and going from nine to ten keep collection buttons in place")
func tasksHomeGridStableCountWidth() throws {
  for inline in [true, false] {
    func size(_ count: Int?) throws -> CGSize {
      let card = MobileTaskCollectionCard(collection: .scheduled, count: count, inline: inline)
      return try #require(ImageRenderer(content: card.fixedSize()).nsImage).size
    }
    let initial = try size(nil)
    #expect(initial.height >= 44)
    for count in [0, 1, 9, 10, 56, 99] {
      #expect(try size(count) == initial)
    }
    #expect(try size(12345).width > initial.width)
  }
}
