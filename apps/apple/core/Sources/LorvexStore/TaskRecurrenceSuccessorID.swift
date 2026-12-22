import CryptoKit
import Foundation

/// Stable UUIDv8 identities of what completing one recurring occurrence makes:
/// its direct successor, and the successor's copies of the occurrence's
/// checklist items and reminders. Re-completion addresses the same row instead
/// of creating a second branch, and two devices that complete the same
/// occurrence before they sync make the same rows instead of two sets.
public enum TaskRecurrenceSuccessorID {
  public static func make(parentTaskId: String, recurrenceGroupId: String) -> String {
    derive(
      domain: "lorvex.task-recurrence-successor.v1", from: parentTaskId, recurrenceGroupId)
  }

  /// The identity of `successorId`'s copy of the parent's checklist item or
  /// reminder `sourceId`.
  public static func makeChild(successorId: String, sourceId: String) -> String {
    derive(domain: "lorvex.task-recurrence-successor-child.v1", from: successorId, sourceId)
  }

  private static func derive(domain: String, from first: String, _ second: String) -> String {
    var material = Data()
    material.append(contentsOf: domain.utf8)
    material.append(0)
    material.append(contentsOf: first.utf8)
    material.append(0)
    material.append(contentsOf: second.utf8)

    var bytes = Array(SHA256.hash(data: material).prefix(16))
    bytes[6] = (bytes[6] & 0x0F) | 0x80
    bytes[8] = (bytes[8] & 0x3F) | 0x80

    var output = ""
    output.reserveCapacity(36)
    for index in bytes.indices {
      if index == 4 || index == 6 || index == 8 || index == 10 {
        output.append("-")
      }
      output.append(hex(bytes[index] >> 4))
      output.append(hex(bytes[index] & 0x0F))
    }
    return output
  }

  private static func hex(_ nibble: UInt8) -> Character {
    Character(String(UnicodeScalar(nibble < 10 ? 48 + nibble : 87 + nibble)))
  }
}
