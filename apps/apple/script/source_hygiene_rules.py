"""The rules `verify_source_hygiene.py` checks.

A rule belongs here when it is about the source itself: an API the app must not
call, or a modifier every use of another must carry. It covers a whole tree
where it can, so new files obey it too. Layout, wording, names and behavior are
not pinned here; tests that run or draw the code hold those.
"""
from __future__ import annotations

APP = "Sources/LorvexApple"
VIEWS = f"{APP}/Views"
CORE = "Sources/LorvexCore"
MOBILE = "Sources/LorvexMobile"
WIDGET_VIEWS = "Sources/LorvexWidgetViews"
WIDGET_EXTENSION = "Sources/LorvexWidgetExtension"


def absent_from(files: tuple[str, ...], fragments: tuple[str, ...]) -> list[tuple]:
    return [("absent", ("file", file), fragment) for file in files for fragment in fragments]


# SwiftUI does not gate its animation drivers on Reduce Motion, so every
# animation goes through the helpers in this file on every platform.
REDUCE_MOTION = f"{CORE}/Support/LorvexReduceMotion.swift"
MOTION = [
    ("absent_except", ("dir", "Sources", True), driver, [REDUCE_MOTION])
    for driver in ("withAnimation(", "withAnimation {", ".animation(", ".symbolEffect(.bounce")
]

CRASHES = [
    # The failable Binding(_:) force-unwraps its source on every read, and a
    # closing sheet reads once more after the value is gone.
    ("absent", ("dir", "Sources", True), "Binding($"),
    # A ViewThatFits candidate can be evaluated off the main thread, where a
    # main-actor ForEach closure traps.
    ("view_that_fits_no_foreach", ("dir", "Sources", True)),
]

# A view that reacts only to a click takes a focus stop and Return and Space
# through lorvexKeyboardActivation. The listed files hold one tap each that
# needs none: the month cell's chips sit inside a cell that is the focus stop,
# the week grid's empty-area tap creates an event (New Event is the keyboard
# path), quick add and checklist taps only focus fields that Tab reaches, the
# toast and the milestone card dismiss themselves, and VoiceOver moves the
# all-day strip's edge as a slider.
KEYBOARD = [
    ("paired", ("dir", APP, True), ".onTapGesture", ".lorvexKeyboardActivation", {
        f"{VIEWS}/CalendarMonthGridDayCell.swift": 1,
        f"{VIEWS}/CalendarWeekGridAllDayRows.swift": 1,
        f"{VIEWS}/CalendarWeekGridView.swift": 1,
        f"{VIEWS}/HabitMilestoneCelebrationView.swift": 1,
        f"{VIEWS}/LorvexToast.swift": 1,
        f"{VIEWS}/QuickAddRow.swift": 1,
        f"{VIEWS}/TaskDetailChecklistSection.swift": 1,
    }),
    # The system draws Settings' menu item and its ⌘, on its own.
    ("absent", ("file", f"{APP}/App/LorvexAppCommands.swift"), "CommandGroup(replacing: .appSettings)"),
]

# Stored days are Gregorian. A date made from their numbers in the device's
# calendar lands in 1483 where that calendar is Buddhist and in 2648 where it is
# Persian, which no test sees on a device that shows Gregorian dates. A file that
# makes a date from a year therefore names the Gregorian calendar.
# HabitWeekdayRhythm takes that calendar from its caller, and the capture parser
# from its vocabulary.
DAYS = [
    ("needs", ("dir", "Sources", True), r"DateComponents\(\s*year:|omponents\.year = ", "gregorian", [
        f"{CORE}/Models/HabitWeekdayRhythm.swift",
        f"{CORE}/Support/LorvexCaptureParser.swift",
    ]),
]

COMPONENTS = [
    # Its always-shown scroll bar draws no opaque track over the page.
    *[
        ("absent_except", ("dir", root, True), scroll, allowed)
        for root, allowed in ((APP, []), (CORE, [f"{CORE}/Support/LorvexScrollView.swift"]))
        for scroll in (" ScrollView {", " ScrollView(")
    ],
    ("form_controls", ("dir", "Sources", True)),
    ("absent", ("dir", VIEWS, True), "ContentUnavailableView"),
    # Notes go through the editors that keep typing, undo and pasted styles right.
    *[
        ("absent_call", ("file", file), "TextEditor")
        for file in (
            f"{VIEWS}/TaskDetailNotesSection.swift",
            f"{VIEWS}/CalendarEventFormFields.swift",
            f"{MOBILE}/MobileTaskDetailContent.swift",
        )
    ],
    # An open section of a long list builds only the rows on screen.
    ("paired", ("file", f"{VIEWS}/TasksWorkspaceComponents.swift"), "VStack(", "LazyVStack(", {}),
    # A pick in the sidebar goes through the list's selection. A navigation call
    # beside it draws the outgoing page once with the incoming page's state.
    *absent_from(
        (f"{VIEWS}/SidebarView.swift", f"{VIEWS}/SidebarComponents.swift", f"{VIEWS}/SidebarListSection.swift"),
        ("store.navigateToWorkspace(", "store.openTaskListScope("),
    ),
]

TYPE_AND_COLOR = [
    # Mac views name a role of LorvexDesign.Typography, not a bare text style.
    *[
        ("absent", ("dir", VIEWS, False), f".font(.{style}")
        for style in ("caption", "footnote", "headline", "body", "callout", "subheadline")
    ],
    # The past fades its marks, never its words.
    *[
        ("absent", ("dir", root, False), fade)
        for root in (MOBILE, VIEWS)
        for fade in ("isPast ? 0.45", "isPast == true ? 0.45")
    ],
]

WIDGETS = [
    # WidgetKit draws only SwiftUI views. On macOS the borderless button style
    # is an AppKit control, so a widget shows a yellow placeholder in its place,
    # which the headless widget gallery cannot reveal.
    *[
        ("absent", ("dir", root, True), style)
        for root in (WIDGET_VIEWS, WIDGET_EXTENSION)
        for style in (".buttonStyle(.borderless)", "BorderlessButtonStyle")
    ],
    # Text takes a role of WidgetType: macOS text styles run smaller than those
    # of iOS, so a bare style leaves a Mac widget's text small and its levels
    # alike. Glyphs, numerals and the Lock Screen keep their own sizes.
    *absent_from(
        (
            f"{WIDGET_VIEWS}/LorvexWidgetSmallView.swift",
            f"{WIDGET_VIEWS}/LorvexWidgetSystemView.swift",
            f"{WIDGET_VIEWS}/LorvexWidgetTaskRowView.swift",
            f"{WIDGET_VIEWS}/LorvexWidgetStateBadge.swift",
            f"{WIDGET_VIEWS}/LorvexHabitsWidgetView.swift",
            f"{WIDGET_VIEWS}/LorvexProgressWidgetView.swift",
            f"{WIDGET_EXTENSION}/LorvexHabitsWidget.swift",
            f"{WIDGET_EXTENSION}/LorvexProgressWidget.swift",
        ),
        (
            ".font(.caption", ".font(.footnote", ".font(.subheadline", ".font(.callout",
            ".font(.body", ".font(.headline", ".font(.title3",
        ),
    ),
]

RULES = [
    *MOTION,
    *CRASHES,
    *KEYBOARD,
    *DAYS,
    *COMPONENTS,
    *TYPE_AND_COLOR,
    *WIDGETS,
]
