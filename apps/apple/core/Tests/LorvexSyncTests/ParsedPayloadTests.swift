import LorvexDomain
import XCTest

@testable import LorvexSync

final class ParsedPayloadTests: XCTestCase {
  func testEachPayloadReadsAsItsOwnValue() {
    for _ in 0..<2 {
      XCTAssertEqual(ParsedPayload.read(#"{"a":1}"#), .object(["a": .int(1)]))
      XCTAssertEqual(ParsedPayload.read(#"{"a":2}"#), .object(["a": .int(2)]))
      XCTAssertNil(ParsedPayload.read(#"{"a":"#))
    }
  }
}
