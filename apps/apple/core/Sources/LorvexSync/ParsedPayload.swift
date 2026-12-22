import LorvexDomain
import Synchronization

/// Reads the JSON of a sync payload.
///
/// Validating, applying and checking one record each read its payload, so the
/// last payload read is kept with its value and a record is parsed once.
enum ParsedPayload {
  private static let last = Mutex<(text: String, value: JSONValue)?>(nil)

  /// The value of `payload`, or nil when it is not valid JSON.
  static func read(_ payload: String) -> JSONValue? {
    if let known = last.withLock({ $0 }), known.text == payload { return known.value }
    guard let value = JSONValue.parse(payload) else { return nil }
    last.withLock { $0 = (payload, value) }
    return value
  }
}
