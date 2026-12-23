import SwiftUI

/// A conference destination found in a calendar event. The original URL
/// remains in its original field, including any provider notes.
public struct LorvexConferenceLink: View {
  let url: URL

  public init(_ url: URL) {
    self.url = url
  }

  public var body: some View {
    Link(destination: url) {
      Label {
        Text(CalendarConferenceCopy.join)
      } icon: {
        Image(systemName: "video")
      }
    }
    .buttonStyle(.borderedProminent)
    .accessibilityIdentifier("calendar.event.joinMeeting")
  }
}

public enum CalendarConferenceCopy {
  public static var join: String {
    String(
      localized: "calendar.event.join_meeting", defaultValue: "Join Meeting", table: "Localizable",
      bundle: CoreL10n.bundle)
  }
}
