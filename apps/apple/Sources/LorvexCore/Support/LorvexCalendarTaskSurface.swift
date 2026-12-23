import SwiftUI

extension View {
  /// The surface a task wears on a calendar's time grid and all-day strip, on
  /// every platform: a plain card with a thin outline, where an event wears
  /// its calendar's color and a leading rail. Time the user set aside for
  /// their own work then never reads like a meeting, and the accent is left
  /// for the task that is running or selected. The card is opaque, so a time
  /// grid's hour lines and now line pass under it instead of through its text.
  ///
  /// - Parameters:
  ///   - isDone: A finished task's outline fades; it stays on the calendar as
  ///     the day's record without competing with open work.
  ///   - isEmphasized: A task running now or selected takes the accent.
  ///   - cornerRadius: The corner radius of the surface's rounded rectangle.
  ///   - lineWidth: The outline's width.
  public func lorvexCalendarTaskSurface(
    isDone: Bool, isEmphasized: Bool = false, cornerRadius: CGFloat, lineWidth: CGFloat = 1
  ) -> some View {
    let accent = LorvexDesign.Palette.accent
    let shape = RoundedRectangle(cornerRadius: cornerRadius)
    return
      background {
        shape.fill(LorvexDesign.Palette.card)
        if isEmphasized { shape.fill(accent.opacity(0.12)) }
      }
      .overlay {
        shape.strokeBorder(
          isEmphasized ? accent : Color.primary.opacity(isDone ? 0.1 : 0.2), lineWidth: lineWidth)
      }
  }
}
