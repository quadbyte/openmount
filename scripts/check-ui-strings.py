#!/usr/bin/env python3
"""check-ui-strings.py - the view-copy gate.

Two invariants, both enforced in CI (called from scripts/test.sh):

1. NO INLINE VIEW COPY. Every user-facing string the view layer renders
   comes from the UIStrings catalog (Sources/OpenMountCore/Views/
   UIStrings.swift). A string literal in a view is copy that a fork can
   only change by editing view logic, which is exactly the conflict the
   catalog exists to prevent.

2. NO DEAD CATALOG ENTRIES. Every catalog entry has a consumer in
   Sources/. An entry nothing renders is a false claim of extensibility
   (this gate exists because a 61-constant catalog shipped with zero
   consumers).

A third rule keeps the suite fork-neutral: a view test that re-types a
catalog value as a literal breaks when a fork rebrands, so probe
assertions must compare against the catalog constant.

Exceptions: a genuine non-copy literal that the rules below flag gets a
trailing `// ui-strings:allow - <reason>` (the reason is required).
Test references do not count as consumers.

Usage:
    python3 scripts/check-ui-strings.py            exit 1 on any violation
    python3 scripts/check-ui-strings.py --quiet    summary lines only
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Sources/OpenMountCore/Views/UIStrings.swift"
MARKER = re.compile(r"//\s*ui-strings:allow\s+-\s*\S")

# Calls whose leading positional string-literal argument is copy.
DISPLAY_CALLS = [
    "Text", "Button", "Label", "Toggle", "Section", "Picker", "TextField",
    "SecureField", "ProgressView", "Stepper", "DatePicker", "Link", "Menu",
    "GroupBox", "LabeledContent", "DisclosureGroup", "Window", "WindowGroup",
    "LabeledRow", "PickerOption", "reviewRow", "connectionError",
    "NSMenuItem", "NSAlert", "LocalizedStringKey",
]
# View modifiers: `.help("...")` and friends.
MODIFIER_CALLS = [
    "help", "alert", "confirmationDialog", "navigationTitle",
    "accessibilityLabel", "accessibilityHint",
]
# Keyword arguments and assignment targets that carry copy.
COPY_LABELS = [
    "title", "withTitle", "footnote", "message", "placeholder", "prompt",
    "label", "text", "toolTip", "tooltip", "messageText", "informativeText",
    "finishing", "statusText", "errorMessage", "warning", "subtitle", "help",
]
# View tests compare probe output against these; a literal equal to a
# catalog value on such a line re-types copy the catalog owns.
PROBE_ACCESSORS = [
    "labelText", "texts(", "toggleLabels(", "progressLabels(",
    "forEachTextRows(", "textString(", "forEachText(",
]


def view_files():
    files = [
        p for p in sorted((ROOT / "Sources/OpenMountCore/Views").glob("*.swift"))
        if p.name != CATALOG.name
    ]
    files.append(ROOT / "Sources/OpenMount/App.swift")
    files.append(ROOT / "Sources/OpenMountCore/MenuBarController.swift")
    return [p for p in files if p.exists()]


def literal_at(text, start):
    """start indexes an opening quote. Returns (content, end) or None.

    Tracks \\( ... ) interpolation with balanced parentheses so an
    interpolated expression never ends the literal early.
    """
    if text.startswith('"""', start):
        end = text.find('"""', start + 3)
        return None if end == -1 else (text[start + 3:end], end + 2)
    i = start + 1
    depth = 0
    out = []
    while i < len(text):
        ch = text[i]
        if depth == 0:
            if ch == "\\":
                if i + 1 < len(text) and text[i + 1] == "(":
                    depth = 1
                    out.append("\\(")
                    i += 2
                    continue
                out.append(text[i:i + 2])
                i += 2
                continue
            if ch == '"':
                return ("".join(out), i)
            out.append(ch)
            i += 1
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == '"':
            nested = literal_at(text, i)
            if nested is None:
                return None
            out.append(text[i:nested[1] + 1])
            i = nested[1] + 1
            continue
        out.append(ch)
        i += 1
    return None


def strip_comments(text):
    """Blank out // and /* */ comments, preserving offsets and newlines."""
    out = list(text)
    i, n = 0, len(text)
    while i < n:
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j == -1 else j
            for k in range(i, j):
                out[k] = " "
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i)
            j = n if j == -1 else j + 2
            for k in range(i, j):
                out[k] = "\n" if text[k] == "\n" else " "
            i = j
        elif text[i] == '"':
            lit = literal_at(text, i)
            if lit is None:
                break
            i = lit[1] + 1
        else:
            i += 1
    return "".join(out)


def blank_string_text(text):
    """Space out string-literal text, keeping offsets and the code inside
    \\( ... ) interpolations, so only code tokens remain searchable."""
    out = list(text)
    i, n = 0, len(text)
    while i < n:
        if text[i] == '"':
            lit = literal_at(text, i)
            if lit is None:
                break
            j = i + 1
            depth = 0
            while j < lit[1]:
                ch = text[j]
                if depth == 0 and ch == "\\" and text.startswith("\\(", j):
                    depth = 1
                    j += 2
                    continue
                if depth == 0:
                    if ch == '"':
                        nested = literal_at(text, j)
                        if nested is None:
                            break
                        for k in range(j, nested[1] + 1):
                            out[k] = " "
                        j = nested[1] + 1
                        continue
                    out[j] = "\n" if ch == "\n" else " "
                else:
                    if ch == "(":
                        depth += 1
                    elif ch == ")":
                        depth -= 1
                j += 1
            for k in range(i, min(i + 1, n)):
                out[k] = " "
            if lit[1] < n:
                out[lit[1]] = " "
            i = lit[1] + 1
            continue
        i += 1
    return "".join(out)


def is_copy(content):
    """False for literals with no visible words: empty, whitespace, or
    escape-only separators such as "\\n"."""
    plain = content
    for escaped, _ in (("\\n", ""), ("\\t", ""), ("\\r", ""), ("\\0", "")):
        plain = plain.replace(escaped, "")
    return bool(plain.replace("\\", "").strip())


def line_of(text, index):
    return text.count("\n", 0, index) + 1


def arg_spans(text, open_index):
    """(start, end) spans of the top-level arguments of the call whose
    opening parenthesis is at open_index."""
    starts = []
    close = len(text)
    i = open_index
    depth = 0
    while i < len(text):
        ch = text[i]
        if ch == '"':
            lit = literal_at(text, i)
            if lit is None:
                break
            i = lit[1] + 1
            continue
        if ch in "({[":
            depth += 1
            if depth == 1:
                starts.append(i + 1)
        elif ch in ")}]":
            depth -= 1
            if depth == 0:
                close = i
                break
        elif ch == "," and depth == 1:
            starts.append(i + 1)
        i += 1
    bounds = starts + [close]
    return list(zip(starts, bounds[1:]))


def literals_in_argument(text, start, end):
    """Copy literals in one argument. A positional argument is copy in
    full (also inside a ternary or format call); a labelled argument only
    when its label names copy AND the literal is its leading token."""
    i = start
    n = len(text)
    while i < n and text[i] in " \t\n":
        i += 1
    label = re.match(r"([A-Za-z_]\w*)\s*:", text[i:end])
    if label:
        if label.group(1) not in COPY_LABELS:
            return []
        i += label.end()
        while i < n and text[i] in " \t\n":
            i += 1
        if i < end and text[i] == '"':
            lit = literal_at(text, i)
            return [(i, lit[0])] if lit and is_copy(lit[0]) else []
        return []
    found = []
    while i < end:
        if text[i] == '"':
            lit = literal_at(text, i)
            if lit is None:
                break
            if is_copy(lit[0]):
                found.append((i, lit[0]))
            i = lit[1] + 1
            continue
        i += 1
    return found


def scan_view_file(path):
    """Every inline-copy violation in one view-layer file."""
    raw = path.read_text()
    text = strip_comments(raw)
    raw_lines = raw.split("\n")
    found = []

    def record(index, rule, detail, content):
        line = line_of(text, index)
        if MARKER.search(raw_lines[line - 1]):
            return
        found.append((str(path.relative_to(ROOT)), line, rule, detail, content))

    def hits(match, name):
        for start, end in arg_spans(text, match.end() - 1):
            for index, content in literals_in_argument(text, start, end):
                record(index, "inline-copy", name, content)

    names = "|".join(re.escape(c) for c in DISPLAY_CALLS)
    for m in re.finditer(r"(?<![\w.])(?:%s)\s*\(" % names, text):
        hits(m, m.group(0)[:-1].strip())
    mods = "|".join(re.escape(c) for c in MODIFIER_CALLS)
    for m in re.finditer(r"\.(?:%s)\s*\(" % mods, text):
        hits(m, "." + m.group(0)[1:-1].strip())
    labels = "|".join(COPY_LABELS)
    for m in re.finditer(r"(?<![\w])(?:%s)\s*:\s*\"" % labels, text):
        lit = literal_at(text, m.end() - 1)
        if lit and is_copy(lit[0]):
            record(m.start(), "inline-copy", m.group(0).split(":")[0].strip() + ":", lit[0])
    for m in re.finditer(r"\b(?:%s)\s*=\s*\"" % labels, text):
        lit = literal_at(text, m.end() - 1)
        if lit and is_copy(lit[0]):
            record(m.start(), "inline-copy", m.group(0).split("=")[0].strip() + " =", lit[0])
    for m in re.finditer(r"\breturn\s+\"", text):
        lit = literal_at(text, m.end() - 1)
        if lit and is_copy(lit[0]):
            record(m.start(), "inline-copy", "return", lit[0])
    return found


def catalog_text():
    return strip_comments(CATALOG.read_text()) if CATALOG.exists() else ""


def catalog_definitions():
    """(names, static values) defined in the catalog."""
    text = catalog_text()
    names = re.findall(r"\bstatic\s+(?:let|var|func)\s+(\w+)", text)
    values = []
    for m in re.finditer(
        r"\bstatic\s+let\s+(\w+)(?:\s*:\s*[\w.]+)?\s*=\s*\"", text
    ):
        lit = literal_at(text, m.end() - 1)
        if lit:
            values.append((m.group(1), lit[0]))
    return names, values


def dead_entries():
    """Catalog names with no consumer in Sources/ outside their definition."""
    code = blank_string_text(catalog_text())
    names, _ = catalog_definitions()
    others = ""
    for path in sorted((ROOT / "Sources").rglob("*.swift")):
        if path != CATALOG:
            others += strip_comments(path.read_text())
    dead = []
    for name in names:
        external = len(re.findall(r"UIStrings\s*\.\s*%s\b" % re.escape(name), others))
        internal = len(re.findall(r"\b%s\b" % re.escape(name), code)) - len(
            re.findall(r"\bstatic\s+(?:let|var|func)\s+%s\b" % re.escape(name), code)
        )
        if external + internal == 0:
            dead.append(name)
    return dead


def fork_hostile_test_literals():
    """Probe assertions that re-type a static catalog value as a literal."""
    _, values = catalog_definitions()
    static_values = {v for _, v in values if "\\(" not in v and is_copy(v)}
    found = []
    accessors = "|".join(re.escape(a) for a in PROBE_ACCESSORS)
    for path in sorted((ROOT / "Tests/OpenMountTests").rglob("*.swift")):
        raw = path.read_text()
        text = strip_comments(raw)
        raw_lines = raw.split("\n")
        for m in re.finditer(r"\"", text):
            lit = literal_at(text, m.start())
            if not lit or lit[0] not in static_values:
                continue
            line = line_of(text, m.start())
            if not re.search(accessors, raw_lines[line - 1]):
                continue
            if MARKER.search(raw_lines[line - 1]):
                continue
            found.append((str(path.relative_to(ROOT)), line, lit[0]))
    return found


def main():
    quiet = "--quiet" in sys.argv
    violations = []
    for path in view_files():
        violations.extend(scan_view_file(path))
    dead = dead_entries()
    hostile = fork_hostile_test_literals()

    if not quiet:
        for rel, line, rule, detail, content in violations:
            shown = content if len(content) <= 70 else content[:67] + "..."
            print("INLINE-COPY  %s:%d  %s  \"%s\"" % (rel, line, detail, shown))
        for name in dead:
            print("DEAD-ENTRY   %s  UIStrings.%s has no consumer in Sources/" % (
                str(CATALOG.relative_to(ROOT)), name))
        for rel, line, content in hostile:
            print("TEST-LITERAL %s:%d  probe assertion re-types catalog value \"%s\"" % (
                rel, line, content))
    ok = not violations and not dead and not hostile
    print("check-ui-strings: %s (%d inline, %d dead, %d test literals)" % (
        "OK" if ok else "FAIL", len(violations), len(dead), len(hostile)))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
