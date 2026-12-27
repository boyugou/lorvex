#if os(macOS)
  import SwiftUI

  /// Mac workspaces share the marker and text columns of a task row.
  /// A date starts at the visible edge of a marker. Row text follows the marker.
  public enum WorkspaceTaskColumns {
    public static let edge = LorvexDesign.Spacing.l
    public static let rowInset = LorvexDesign.Spacing.s
    public static let markerWidth: CGFloat = 24
    public static let markerSpacing = LorvexDesign.Spacing.m
    public static let markerLeading = edge + rowInset
    public static let sectionIconWidth: CGFloat = 16
    /// Align dates to the visible icon inside the wider completion target.
    static let dateInset = rowInset + (markerWidth - sectionIconWidth) / 2
    public static let dateLeading = edge + dateInset
    public static let markerSpan = markerWidth + markerSpacing
    public static let titleInset = rowInset + markerSpan
    public static let textLeading = edge + titleInset
  }

  /// A label starting on the marker column, including when its title wraps.
  public struct WorkspaceMarkerLabelStyle: LabelStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
      HStack(alignment: .firstTextBaseline, spacing: WorkspaceTaskColumns.markerSpacing) {
        configuration.icon.frame(width: WorkspaceTaskColumns.markerWidth).accessibilityHidden(true)
        configuration.title
      }
    }
  }
#endif
