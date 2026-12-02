"""Check navigation from the project documentation index on GitHub."""

import re
from pathlib import Path
from urllib.parse import unquote, urlsplit


# Repository documents use inline Markdown links, often with a code-styled
# label. Skip examples in fences, inline code, and HTML comments.
LINK_OR_LITERAL = re.compile(
    r"<!--.*?-->|^[ ]{0,3}(?P<fence>`{3,}|~{3,})[^\n]*\n.*?^[ ]{0,3}(?P=fence)[ \t]*$"
    r"|(?P<ticks>`+)[^\n]*?(?P=ticks)"
    r"|(?<!!)\[[^]\n]*\]\(\s*(?:<(?P<angle>[^>\n]+)>|(?P<url>[^\s)]+))"
    r"(?:[ \t]+[\"'][^\"'\n]*[\"'])?\s*\)",
    re.MULTILINE | re.DOTALL,
)


def index_errors(docs: Path) -> list[str]:
    docs = docs.resolve()
    index = docs / "INDEX.md"
    if not index.is_file():
        return ["Missing docs/INDEX.md"]
    documents = set(docs.rglob("*.md"))
    pending = [index]
    reached = set()
    errors = []
    while pending:
        page = pending.pop()
        if page in reached:
            continue
        reached.add(page)
        for match in LINK_OR_LITERAL.finditer(page.read_text(encoding="utf-8")):
            link = match["url"] or match["angle"]
            if not link:
                continue
            url = urlsplit(link)
            if url.scheme or url.netloc or not url.path or url.path.startswith("/"):
                continue
            target = (page.parent / unquote(url.path)).resolve()
            if target in documents:
                pending.append(target)
            elif target.is_relative_to(docs) and target.is_dir() and target != docs:
                # GitHub's folder listing lets the reader open each descendant.
                pending.extend(doc for doc in documents if doc.is_relative_to(target) and doc not in reached)
            elif page == index and not target.exists():
                errors.append(f"Broken link in docs/INDEX.md: {link}")
    for page in sorted(documents - reached):
        errors.append(f"Not reachable from docs/INDEX.md: docs/{page.relative_to(docs)}")
    return errors
