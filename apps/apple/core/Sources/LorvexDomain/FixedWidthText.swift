/// Writes the short date and time strings of fixed width. `String(format:)`
/// takes microseconds for each, and one refresh renders thousands of them.
struct FixedWidthText {
  private let bytes: UnsafeMutableBufferPointer<UInt8>
  private var position = 0

  /// A string of `length` ASCII characters, every one of which `write` fills.
  static func string(length: Int, _ write: (inout FixedWidthText) -> Void) -> String {
    String(unsafeUninitializedCapacity: length) { bytes in
      var text = FixedWidthText(bytes: bytes)
      write(&text)
      return text.position
    }
  }

  private init(bytes: UnsafeMutableBufferPointer<UInt8>) { self.bytes = bytes }

  /// `value`, which fits in `width` digits, padded with zeros.
  mutating func number(_ value: Int, width: Int) {
    var rest = value
    for index in (position..<position + width).reversed() {
      bytes[index] = UInt8(ascii: "0") + UInt8(rest % 10)
      rest /= 10
    }
    position += width
  }

  mutating func mark(_ character: Unicode.Scalar) {
    bytes[position] = UInt8(ascii: character)
    position += 1
  }
}
