#!/usr/bin/env python3
"""Check that every component this repository ships has a contract document.

    python3 scripts/verify-contracts.py

Exit status: 0 every component is documented, 1 otherwise.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs" / "reference"

# The components this repository exports. Written once, here.
COMPONENTS = {
    "eutopia-tools": "registry",
    "eutopia-tool-terminal": "terminal",
    "eutopia-tool-fs": "files",
    "eutopia-tool-search": "search",
    "eutopia-tool-web": "web",
    "eutopia-tool-todo": "todo",
    "eutopia-tool-ask-user": "ask-user",
    "eutopia-tool-subagent": "subagent",
    "eutopia-skill": "skills",
    "eutopia-tool-credential": "credential",
}

DOCUMENTS = sorted(COMPONENTS.values())

failures: list[str] = []
passes = 0


def check(name: str, ok: bool, detail: str = "") -> None:
    global passes
    if ok:
        passes += 1
        print(f"ok   {name}")
    else:
        failures.append(name)
        print(f"FAIL {name}" + (f"\n     {detail}" if detail else ""))


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def test_every_component_has_a_document() -> None:
    missing = []
    for component, doc in COMPONENTS.items():
        path = DOCS / f"{doc}.md"
        if not path.exists():
            missing.append(f"{component}: no {doc}.md")
        elif component not in read(path) and component not in read(ROOT / "README.md"):
            missing.append(f"{component}: named in neither {doc}.md nor README")
    check("every component is named in a document", not missing, "; ".join(missing))


def test_every_document_has_a_scope() -> None:
    missing = [d for d in DOCUMENTS
               if not re.search(r"^#{2,4} (Scope|范围)$", read(DOCS / f"{d}.md"), re.M)]
    check("every document states its scope", not missing, ", ".join(missing))


def test_scope_states_what_it_excludes() -> None:
    vague = []
    for d in DOCUMENTS:
        text = read(DOCS / f"{d}.md")
        m = re.search(r"^#{2,4} (Scope|范围)\n\n(.*?)(?=\n#{1,4} )", text, re.S | re.M)
        if not m:
            continue
        # Two things defeat a naive test: the sentence may be interrupted by a clause, and
        # the prose is hard-wrapped, so "does\nnot" appears as two words on two lines.
        # Collapse whitespace before looking.
        body = re.sub(r"\s+", " ", m.group(2))
        if not re.search(r"(\bdoes not\b|\bdo not\b|不)", body, re.I):
            vague.append(d)
    check("every scope states what the document does not cover", not vague, ", ".join(vague))


def test_non_zero_exit_is_not_an_error() -> None:
    """AGENTS.md rule 3."""
    for doc in ("registry", "terminal", "search"):
        text = read(DOCS / f"{doc}.md").lower()
        check(f"{doc}: a non-zero exit is described as output, not an error",
              "non-zero exit" in text or "非零退出" in text)


def test_skill_grants_nothing() -> None:
    """AGENTS.md rule 6."""
    text = read(DOCS / "skills.md").lower()
    check("skills: a skill is described as granting nothing",
          "grants nothing" in text or "不授予" in text)


def test_tool_does_not_implement_capability() -> None:
    """AGENTS.md rule 1."""
    text = read(DOCS / "registry.md").lower()
    check("the registry is not described as executing a tool",
          "does not execute" in text or "不执行" in text)


def test_readme_lists_every_component() -> None:
    readme = read(ROOT / "README.md")
    missing = [c for c in COMPONENTS if c not in readme]
    check("the README names every component", not missing, ", ".join(missing))


def test_no_private_topology() -> None:
    pattern = re.compile(r"(astra-lab\.org|nb\.internal|10\.\d+\.\d+\.\d+|192\.168\.|\.kdbx|KeePass)")
    offenders = []
    for path in list(DOCS.glob("*.md")) + [ROOT / "README.md", ROOT / "AGENTS.md"]:
        for i, line in enumerate(read(path).splitlines(), 1):
            if pattern.search(line):
                offenders.append(f"{path.name}:{i}")
    check("committed content names no internal host or credential path",
          not offenders, ", ".join(offenders))


def main() -> int:
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    for t in tests:
        t()
    print(f"\npassed: {passes}  failed: {len(failures)}")
    if failures:
        print("\nfailures:")
        for f in failures:
            print(f"  {f}")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
