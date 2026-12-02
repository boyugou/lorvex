import tempfile
import unittest
from pathlib import Path

from documentation_index import index_errors


class DocumentationIndexTests(unittest.TestCase):
    def test_folder_listing_and_linked_pages_remain_navigable(self):
        with tempfile.TemporaryDirectory() as directory:
            docs = Path(directory)
            (docs / "releases").mkdir()
            (docs / "releases/new-build.md").touch()
            (docs / "guide.md").write_text("[Setup](<New Machine.md#setup>)")
            (docs / "New Machine.md").write_text("[Guide](guide.md)")
            (docs / "INDEX.md").write_text("[`Guide`](guide.md) and [Build records](releases/)")
            self.assertEqual(index_errors(docs), [])

    def test_old_link_and_examples_cannot_hide_an_orphan(self):
        with tempfile.TemporaryDirectory() as directory:
            docs = Path(directory)
            (docs / "orphan.md").touch()
            (docs / "INDEX.md").write_text(
                "[Old](missing.md)\n`[Example](orphan.md)`\n"
                "```md\n[Fenced](orphan.md)\n```\n<!-- [Hidden](orphan.md) -->"
            )
            self.assertEqual(index_errors(docs), [
                "Broken link in docs/INDEX.md: missing.md",
                "Not reachable from docs/INDEX.md: docs/orphan.md",
            ])
