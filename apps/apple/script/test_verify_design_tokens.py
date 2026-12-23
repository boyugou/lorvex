"""Unit tests for verify_design_tokens.py."""
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import verify_design_tokens as vdt


class DesignTokenVerifierTests(unittest.TestCase):
    def scan(self, source: str) -> list[str]:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "Sources/LorvexApple/Views"
            target.mkdir(parents=True)
            (target / "Sample.swift").write_text(source, encoding="utf-8")
            return vdt.token_failures(root)

    def test_field_value_rules(self) -> None:
        failures = self.scan(
            "Stepper(value: interval, in: 1...99) {\n Text(interval.wrappedValue, format: .number)\n}\n"
            "Stepper(value: count, in: 1...31) { Text(\"\\(count)\") }\n"
            ".pickerStyle(.menu)"
        )
        self.assertEqual(len(failures), 3, failures)
        self.assertEqual(self.scan(
            "Stepper(value: interval, in: 1...99) { Text(frequency.localizedEveryInterval(interval)) }"
        ), [])

    def test_a_section_footer_uses_the_shared_footer(self) -> None:
        self.assertEqual(len(self.scan("Section {\n} footer: {\n  // Why.\n  Text(detail)\n}")), 1)
        self.assertEqual(self.scan("Section {\n} footer: {\n  FormFooter {\n    Text(detail)\n  }\n}"), [])
        self.assertEqual(self.scan("} footer: {\n  DraftSheetFooter(idPrefix: id)\n}"), [])

    def test_raw_hues_in_color_positions_are_flagged(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    "let a = Color.orange",
                    "Text(x).foregroundStyle(.red)",
                    "Chip(tint: .green)",
                    "shape.fill(isDone ? .green : .secondary)",
                    "let b = AnyShapeStyle(.blue)",
                    "let c = Color(red: 0.1, green: 0.2, blue: 0.3)",
                    ".tint(.orange)",
                ]
            )
        )
        self.assertEqual(len(failures), 7, failures)
        self.assertTrue(all("raw system hue" in f for f in failures))

    def test_tokens_and_semantic_styles_pass(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    "Text(x).foregroundStyle(LorvexDesign.Palette.overdue)",
                    "Chip(tint: LorvexDesign.Palette.neutral)",
                    ".foregroundStyle(.secondary)",
                    ".tint(.accentColor)",
                    ".font(LorvexDesign.Typography.tertiaryText)",
                    "RoundedRectangle(cornerRadius: LorvexDesign.Radius.card)",
                    "// Color.orange in a comment is fine",
                ]
            )
        )
        self.assertEqual(failures, [])

    def test_literal_animation_curves_are_flagged(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    "lorvexAnimated(.snappy) { expanded.toggle() }",
                    "lorvexAnimated(.snappy(duration: 0.2)) { x = y }",
                    ".reduceMotionAnimation(.easeOut(duration: 0.12), value: hovering)",
                    "$draft.mode.reduceMotionAnimation(.spring(response: 0.3, dampingFraction: 0.7))",
                    "lorvexAnimated(.default) { step += 1 }",
                    "static let animation = Animation.snappy(duration: 0.18)",
                    "private let curve: Animation = .snappy(duration: 0.2)",
                    "lorvexAnimated(isOpen ? LorvexDesign.Motion.quick : .easeOut) { x = y }",
                    ".reduceMotionAnimation(Animation.interpolatingSpring(stiffness: 80, damping: 9), value: v)",
                ]
            )
        )
        self.assertEqual(len(failures), 9, failures)
        self.assertTrue(all("literal animation curve" in f for f in failures))
        self.assertTrue(all("LorvexDesign.Motion" in f for f in failures))

    def test_animation_rule_ignores_the_color_exemptions(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            picker = root / "Sources/LorvexMobile/MobileIconColorPicker.swift"
            picker.parent.mkdir(parents=True)
            picker.write_text(
                "let hue: Color = .red\nlorvexAnimated(.snappy) { selected = hue }\n",
                encoding="utf-8")
            failures = vdt.token_failures(root)
        self.assertEqual(len(failures), 1, failures)
        self.assertIn("literal animation curve", failures[0])

    def test_motion_token_definitions_are_exempt(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            design = root / "Sources/LorvexCore/Support/LorvexDesign.swift"
            design.parent.mkdir(parents=True)
            design.write_text(
                "public static let quick: Animation = .snappy(duration: 0.18)\n", encoding="utf-8")
            self.assertEqual(vdt.token_failures(root), [])

    def test_motion_tokens_pass(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    "lorvexAnimated(LorvexDesign.Motion.quick) { expanded.toggle() }",
                    "lorvexAnimated { timing.addEndTime() }",
                    ".reduceMotionAnimation(LorvexDesign.Motion.fade, value: hovering)",
                    "$draft.mode.reduceMotionAnimation(LorvexDesign.Motion.standard)",
                    ".progressViewStyle(.linear)",
                    ".reduceMotionAnimation(LorvexDesign.Motion.quick, value: isOn ? 1 : 0)",
                    "lorvexAnimated(.snappy) { x = y }  // lorvex-design-token: allow",
                ]
            )
        )
        self.assertEqual(failures, [])

    def test_fixed_direction_glyphs_are_flagged(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    'Image(systemName: "chevron.right")',
                    'Label(previous, systemImage: "chevron.left")',
                    'Button(title, systemImage: "arrow.right.to.line") {}',
                    'Label(defer, systemImage: "arrow.turn.up.right")',
                    'Image(systemName: "arrow.uturn.left.circle")',
                    'Image(systemName: "arrowtriangle.right.fill")',
                ]
            )
        )
        self.assertEqual(len(failures), 6, failures)
        self.assertTrue(all("fixed-direction glyph" in f for f in failures))

    def test_mirroring_and_symmetric_glyphs_pass(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    'Image(systemName: "chevron.forward")',
                    'Label(previous, systemImage: "chevron.backward")',
                    'Button(title, systemImage: "arrow.forward.to.line") {}',
                    'Image(systemName: "arrow.uturn.backward.circle")',
                    'Image(systemName: "arrow.left.and.right")',
                    'Image(systemName: "arrow.up.left.and.arrow.down.right")',
                    'Image(systemName: "chevron.down")',
                    'Image(systemName: "text.alignleft")',
                    'LorvexDisclosureChevron(isExpanded: isOpen)',
                ]
            )
        )
        self.assertEqual(failures, [])

    def test_hand_drawn_progress_arcs_are_flagged(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    "Circle().trim(from: 0, to: fraction)",
                    "  .trim( from: start, to: end)",
                    "LorvexProgressArc(fraction: fraction, style: tint, lineWidth: 6)",
                    "Circle().stroke(.tertiary, lineWidth: 2)",
                ]
            )
        )
        self.assertEqual(len(failures), 2, failures)
        self.assertTrue(all("hand-drawn progress arc" in f for f in failures))

    def test_fixed_sizes_and_numeric_radii_are_flagged(self) -> None:
        failures = self.scan(
            "\n".join(
                [
                    ".font(.system(size: 11, weight: .medium))",
                    "RoundedRectangle(cornerRadius: 12, style: .continuous)",
                ]
            )
        )
        self.assertEqual(len(failures), 2, failures)
        self.assertIn("fixed point size", failures[0])
        self.assertIn("numeric corner radius", failures[1])

    def test_line_marker_and_allowlist_opt_out(self) -> None:
        marked = self.scan(".font(.system(size: 16))  // lorvex-design-token: allow")
        self.assertEqual(marked, [])
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            allowed = root / "Sources/LorvexCore/Support/LorvexDesignSystem.swift"
            allowed.parent.mkdir(parents=True)
            allowed.write_text("public static let overdue: Color = .red\n", encoding="utf-8")
            self.assertEqual(vdt.token_failures(root), [])

    def test_real_tree_passes(self) -> None:
        self.assertEqual(vdt.token_failures(), [])

    def test_layout_literals_in_extension_views(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "Sources/LorvexWidgetViews/Sample.swift"
            path.parent.mkdir(parents=True)
            path.write_text(
                "import SwiftUI\n"
                "GridItem(.flexible(), spacing: 3)\n"
                ".padding([.top, .leading],\n"
                "         lineCount >= 2 ? -1.5 : 4)\n"
                "VStack(spacing: wide ? 16 : 0) {}\n"
                ".lineSpacing(2)\n", encoding="utf-8")
            failures = vdt.token_failures(root)
        self.assertEqual(failures, [
            f"Sources/LorvexWidgetViews/Sample.swift:{line}: numeric layout spacing {amount} (use LorvexDesign.Spacing)"
            for line, amount in [(2, 3), (4, -1.5), (4, 4), (5, 16), (6, 2)]
        ])

    def test_layout_geometry_and_deliberate_exceptions(self) -> None:
        self.assertEqual(self.scan(
            'import SwiftUI\nText("sample .padding(8)")\n'
            '/* VStack(spacing: 3) */\n'
            '.padding(.top, rows > 1 ? LorvexDesign.Spacing.s : 0)\n'
            '.padding(.trailing, Self.controlsWidth)\n'
            '.padding(-2)  // lorvex-design-token: allow\n'
            'VStack(spacing: 0) {}.padding().frame(width: 44)\n'
        ), [])


if __name__ == "__main__":
    unittest.main()
