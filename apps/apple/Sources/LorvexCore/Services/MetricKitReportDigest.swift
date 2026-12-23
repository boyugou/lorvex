import Foundation

/// What a log row keeps of one MetricKit crash, hang, CPU or disk-write report.
///
/// A report's own JSON lists every thread, one nested object a frame, and runs
/// to a hundred kilobytes; a log row holds eight. Cut to that length it ended
/// inside the first thread, before the one that failed and before the app's
/// build. The digest names the build and the system, and keeps one call stack:
/// the thread the system blames, or the stack most samples were taken in.
struct MetricKitReportDigest: Codable, Equatable, Sendable {
  var appVersion: String?
  var build: String?
  var os: String?
  var device: String?
  /// An Objective-C exception's name and its message before the values are put
  /// in, which can come from a person's own text.
  var exception: String?
  /// What a bad memory access touched.
  var memoryRegion: String?
  /// The call stack as `binary+offset`, in the order the report gives it.
  var frames: [String] = []
  /// How many frames were left out of the middle of a very long stack.
  var omittedFrames: Int?
  /// The identifiers of the app's own binaries in the stack, which find their
  /// symbols (`dwarfdump --uuid`, `atos`).
  var images: [String: String] = [:]

  static let firstFrames = 80
  static let lastFrames = 30
  private static let textLimit = 400

  /// Reads the stack from a call stack tree's `jsonRepresentation()`. Nil when
  /// that holds no frame.
  init?(
    callStackTree: Data, appVersion: String? = nil, build: String? = nil, os: String? = nil,
    device: String? = nil, exception: String? = nil, memoryRegion: String? = nil
  ) {
    guard let path = Node.tree(from: callStackTree)?.blamedPath, !path.isEmpty else { return nil }
    self.appVersion = appVersion
    self.build = build
    self.os = os
    self.device = device
    self.exception = exception.map { String($0.prefix(Self.textLimit)) }
    self.memoryRegion = memoryRegion.map { String($0.prefix(Self.textLimit)) }

    for frame in path {
      if let binary = frame.values["binaryName"], binary.hasPrefix("Lorvex") {
        images[binary] = frame.values["binaryUUID"]
      }
    }
    let names = path.map(\.name)
    let omitted = names.count - Self.firstFrames - Self.lastFrames
    if omitted > 0 {
      frames = Array(names.prefix(Self.firstFrames) + names.suffix(Self.lastFrames))
      omittedFrames = omitted
    } else {
      frames = names
    }
  }

  /// Spaced out, because the log's redaction works on the words between spaces:
  /// one that looks like an address must not take the whole stack with it.
  var json: String? {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
    return (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) }
  }

  /// An object of the report's call stack tree. Its only nested objects are the
  /// next level: the tree holds stacks, a stack its first frames, and a frame the
  /// frames after it.
  private final class Node {
    var values: [String: String] = [:]
    var children: [Node] = []
    private var key = ""

    var samples: Int { values["sampleCount"].flatMap { Int($0) } ?? 0 }
    var name: String {
      let binary = values["binaryName"] ?? values["binaryUUID"] ?? "?"
      return values["offsetIntoBinaryTextSegment"].map { "\(binary)+\($0)" } ?? binary
    }

    /// The blamed stack's frames, following the branch with the most samples.
    /// A crash has one sample and no branches.
    var blamedPath: [Node] {
      let blamed =
        children.first { $0.values["threadAttributed"] == "true" && !$0.children.isEmpty }
        ?? children.max { $0.childSamples < $1.childSamples }
      var path: [Node] = []
      var next = blamed?.heaviestChild
      while let frame = next {
        path.append(frame)
        next = frame.heaviestChild
      }
      return path
    }

    private var childSamples: Int { children.reduce(0) { $0 + $1.samples } }
    private var heaviestChild: Node? { children.max { $0.samples < $1.samples } }

    /// Reads the JSON in one pass. The system's readers refuse more than 512
    /// levels, and a frame takes two: a crash from endless recursion, the
    /// longest stack there is, would be the one without its frames.
    static func tree(from json: Data) -> Node? {
      let bytes = Array(json)
      var open: [Node] = []
      var index = 0
      while index < bytes.count {
        let start = index
        index += 1
        switch bytes[start] {
        case UInt8(ascii: "{"):
          open.append(Node())
        case UInt8(ascii: "}"):
          guard let node = open.popLast() else { return nil }
          guard let parent = open.last else { return node }
          parent.children.append(node)
        case UInt8(ascii: "\""):
          while index < bytes.count, bytes[index] != UInt8(ascii: "\"") {
            index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
          }
          guard index < bytes.count else { return nil }
          let text = String(decoding: bytes[(start + 1)..<index], as: UTF8.self)
          index += 1
          let after = bytes[index...].first { $0 > UInt8(ascii: " ") }
          if after == UInt8(ascii: ":") { open.last?.key = text } else { open.last?.store(text) }
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "z"):
          while index < bytes.count, isWordByte(bytes[index]) { index += 1 }
          open.last?.store(String(decoding: bytes[start..<index], as: UTF8.self))
        default:
          break
        }
      }
      return nil
    }

    private func store(_ value: String) { values[key] = value }

    private static func isWordByte(_ byte: UInt8) -> Bool {
      switch byte {
      case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "."): true
      default: false
      }
    }
  }
}
