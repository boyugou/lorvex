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
    guard !text.isEmpty,
      let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    else { return result }
    let whole = NSRange(text.startIndex..., in: text)
    for match in detector.matches(in: text, range: whole) {
      guard let url = match.url, openableSchemes.contains(url.scheme?.lowercased() ?? ""),
        let range = Range(match.range, in: text),
        let target = Range(range, in: result)
      else { continue }
      result[target].link = url
    }
    return result
  }
}
