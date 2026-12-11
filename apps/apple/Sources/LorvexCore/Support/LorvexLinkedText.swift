import Foundation

/// Text from a calendar provider, a person, or an assistant with the web, mail,
/// and phone links in it made into links, so a meeting link inside a long
/// invitation is one tap and one item for VoiceOver's links rotor, and the rest
/// of the text stays as written.
public enum LorvexLinkedText {
  /// The schemes a link may have to be made tappable. A subscribed calendar or
  /// a pasted note can carry any scheme (`file:`, `smb:`, `shortcuts:`), and a
  /// tap hands the link to the system, so any other link stays plain text. The
  /// same list as ``CalendarTimelineEvent/openableURL``.
  public static let openableSchemes: Set<String> = ["http", "https", "webcal", "mailto", "tel"]

  /// `text` with each openable link in it as a link. The characters are the
  /// text's own: a link's text is what was written, not the address it opens.
  public static func attributed(_ text: String) -> AttributedString {
    var result = AttributedString(text)
    for match in matches(in: text) {
      guard let url = match.url, openableSchemes.contains(url.scheme?.lowercased() ?? ""),
        let range = Range(match.range, in: text),
        let target = Range(range, in: result)
      else { continue }
      result[target].link = url
    }
    return result
  }
}

extension LorvexLinkedText {
  fileprivate static func matches(in text: String) -> [NSTextCheckingResult] {
    guard !text.isEmpty,
      let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    else { return [] }
    return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
  }
}

extension CalendarTimelineEvent {
  /// Prefer a meeting URL in the event's URL field, then look in its location
  /// and notes. Ordinary links still appear in their original fields.
  public var conferenceURL: URL? {
    if let openableURL, Self.isConferenceURL(openableURL) { return openableURL }
    for text in [location, notes].compactMap({ $0 }) {
      if let url = LorvexLinkedText.matches(in: text).compactMap(\.url).first(where: Self.isConferenceURL) {
        return url
      }
    }
    return nil
  }

  private static func isConferenceURL(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
      url.user == nil, url.password == nil
    else { return false }
    let path = url.path.lowercased()
    switch host {
    case "meet.google.com":
      return path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}/?$"#, options: .regularExpression) != nil
        || path.hasPrefix("/lookup/")
    case "teams.microsoft.com", "teams.live.com":
      return path.hasPrefix("/l/meetup-join/") || path.hasPrefix("/meet/")
    default:
      guard host == "zoom.us" || host.hasSuffix(".zoom.us") else { return false }
      return path.hasPrefix("/j/") || path.hasPrefix("/my/") || path.hasPrefix("/wc/join/")
    }
  }
}
