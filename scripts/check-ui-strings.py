#!/usr/bin/env python3
"""check-ui-strings.py - the view-copy gate.

Enforced in CI (called from scripts/test.sh). The UIStrings catalog
(Sources/OpenMountCore/Views/UIStrings.swift) is the one file a fork
edits to change the user-facing string of the view layer. These rules
keep that true. Text produced outside the view layer (service error
and progress text, model-owned display names) is not in the catalog
and not checked here; FORKING.md, "Strings", lists where it lives.

1. NO INLINE VIEW COPY. Every user-facing literal in a view-layer file
   comes from the catalog. Two detectors:
   - construct rules: the literal is an argument of a display call
     (Text, Button, Label, ...), a copy-labelled argument or assignment
     (title:, footnote:, prompt:, ...), or a `return "..."`;
   - prose backstop: any other literal in a view file that reads as a
     multi-word phrase (SUSPECT-COPY). Copy also reaches the screen
     through String variables, ternaries, `??` defaults, computed
     properties and arrays, which no construct rule can see.
   The construct rules see a named display call, a copy-labelled
   argument or assignment, and a `return "..."`; copy that reaches the
   screen by any other construct is caught only if it reads as a phrase.
   The gate is lexical: a single-word label routed through a String
   variable is not detected.

2. TYPED BY THE SURFACE THAT RENDERS IT. SwiftUI view and modifier APIs
   resolve a LocalizedStringKey through the localization table, so copy
   passed to them is a key. AppKit, scene titles, panels, view helpers
   and view logic take String. A String entry passed to a key API
   compiles, renders verbatim, and is invisible to ViewProbe:
   TYPE-MISMATCH flags it. The catalog's declaration grammar is closed,
   and UNPARSED-ENTRY flags a form the gate cannot type.

3. NO DEAD CATALOG ENTRIES. Every entry has a consumer in Sources/.
   (This gate exists because a 61-constant catalog shipped with zero.)
   A catalog function's parameter that shares an entry's name is not a
   consumer of it.

4. FORK-NEUTRAL TESTS. An assertion or probe lookup that re-types a
   catalog value as a literal breaks when a fork rebrands, so it
   compares against the catalog constant (TEST-LITERAL). A value that
   interpolates a Brand constant is matched as it reads today, in full
   or as a fragment that carries the brand's name. Not matched: the
   brand's name on its own (an identity lock compares it with the
   brand), a value that interpolates anything other than Brand
   constants, which has no fixed text, and a fragment of a value that
   interpolates no Brand constant (such a value is matched in full
   only). A literal that merely equals a catalog value, fixture data
   for example, is flagged too: compare with the constant or mark the
   line.

Exceptions: a genuine non-copy literal that a rule flags takes a
trailing `// ui-strings:allow - <reason>` (the reason is required).
Test references do not count as consumers.

Usage:
    python3 scripts/check-ui-strings.py                 everything
    python3 scripts/check-ui-strings.py --quiet         summary only while
        the gate passes; a failing gate lists its violations either way
    python3 scripts/check-ui-strings.py --self-test     pin the rules on
        a synthetic tree (run by scripts/test.sh before the real check)
    python3 scripts/check-ui-strings.py --section TITLE PATH ...
        lists only violations under PATH (a path fragment, matched
        anywhere in the file name) and dead or unparsed entries declared
        in the catalog MARK section whose title contains TITLE. The exit
        code reflects that scope only.

The gate reads the catalog, Brand.swift, Tests/OpenMountTests and the two
view files it names by path (App.swift, MenuBarController.swift). One that
does not exist fails it (MISSING-FILE): a fork that moved the file changes
the path at the top of this script.

Exit 1 on any (in-scope) violation, and on a missing file.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Sources/OpenMountCore/Views/UIStrings.swift"
BRAND = ROOT / "Sources/OpenMountCore/Services/Brand.swift"
TESTS = ROOT / "Tests/OpenMountTests"
APP = ROOT / "Sources/OpenMount/App.swift"
MENU_BAR = ROOT / "Sources/OpenMountCore/MenuBarController.swift"
MARKER = re.compile(r"//\s*ui-strings:allow\s+-\s*\S")

# SwiftUI views whose leading positional argument is a LocalizedStringKey
# when written as a literal.
KEY_VIEWS = [
    "Text", "Button", "Label", "Toggle", "Section", "Picker", "TextField",
    "SecureField", "ProgressView", "Stepper", "DatePicker", "Link", "Menu",
    "GroupBox", "LabeledContent", "DisclosureGroup",
]
# SwiftUI view modifiers that take a LocalizedStringKey the same way.
MODIFIER_CALLS = [
    "help", "alert", "confirmationDialog", "navigationTitle",
    "accessibilityLabel", "accessibilityHint",
]
# Calls whose arguments carry copy: the key APIs plus the String-taking
# surfaces (scene titles, AppKit, this app's view helpers).
DISPLAY_CALLS = KEY_VIEWS + MODIFIER_CALLS + [
    "Window", "WindowGroup", "LabeledRow", "PickerOption", "reviewRow",
    "connectionError", "NSMenuItem", "NSAlert", "LocalizedStringKey",
]
# Keyword arguments and assignment targets that carry copy.
COPY_LABELS = [
    "title", "withTitle", "footnote", "message", "placeholder", "prompt",
    "label", "text", "toolTip", "tooltip", "messageText", "informativeText",
    "finishing", "statusText", "errorMessage", "warning", "subtitle", "help",
    "name", "verbatim",
]
# Test-side lookups of rendered copy.
PROBE_ACCESSORS = [
    "labelText", "texts(", "toggleLabels(", "progressLabels(",
    "forEachTextRows(", "textString(", "forEachText(",
]
ASSERTION = re.compile(r"#\s*(?:expect|require)\s*\(|\bXCTAssert\w*\s*\(")
DECLARATION = re.compile(r"\bstatic\s+(let|var|func)\s+(\w+)")


def view_files():
    files = [
        p for p in sorted((ROOT / "Sources/OpenMountCore/Views").glob("*.swift"))
        if p.name != CATALOG.name
    ]
    files.append(APP)
    files.append(MENU_BAR)
    return [p for p in files if p.exists()]


def required_paths():
    """Every file the gate reads by name. One that does not exist is a
    FAIL: without it the gate would pass with something left unchecked."""
    return (CATALOG, BRAND, TESTS, APP, MENU_BAR)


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
            blank_literal(out, text, i, lit[1])
            i = lit[1] + 1
            continue
        i += 1
    return "".join(out)


def blank_literal(out, text, start, end):
    """Space out the literal text[start:end] in out (quotes included),
    keeping the code inside its interpolations. A literal nested in an
    interpolation is literal text too: its words are not entry names, and
    a parenthesis inside it does not open or close the interpolation."""
    j = start + 1
    while j < end:
        ch = text[j]
        if ch == "\\" and text.startswith("\\\\", j):
            out[j] = out[j + 1] = " "
            j += 2
            continue
        if ch == "\\" and text.startswith("\\(", j):
            depth, j = 1, j + 2
            while j < end and depth:
                if text[j] == '"':
                    nested = literal_at(text, j)
                    if nested is None:
                        return
                    blank_literal(out, text, j, nested[1])
                    j = nested[1] + 1
                    continue
                depth += (text[j] == "(") - (text[j] == ")")
                j += 1
            continue
        if ch != "\n":
            out[j] = " "
        j += 1
    out[start] = out[end] = " "


def is_copy(content):
    """False for literals with no visible words: empty, whitespace, or
    escape-only separators such as "\\n"."""
    plain = content
    for escaped, _ in (("\\n", ""), ("\\t", ""), ("\\r", ""), ("\\0", "")):
        plain = plain.replace(escaped, "")
    return bool(plain.replace("\\", "").strip())


def looks_like_prose(content):
    """A literal that reads as a phrase or a sentence: two or more
    whitespace-separated words (an interpolation counts as a word), one
    of them three letters or longer. Paths, identifiers, symbol names,
    URLs and command arguments do not match."""
    words = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", " X ", content)
    tokens = [
        t for t in re.split(r"\s+", words)
        if t == "X" or ("/" not in t and re.search(r"[A-Za-z]{2,}", t))
    ]
    return len(tokens) >= 2 and any(re.search(r"[A-Za-z]{3,}", t) for t in tokens)


def line_of(text, index):
    return text.count("\n", 0, index) + 1


def call_parts(text, open_index):
    """(close, starts): the index of the bracket closing the call whose
    opening parenthesis is at open_index, and the start index of each of
    its top-level arguments."""
    starts = []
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
                return i, starts
        elif ch == "," and depth == 1:
            starts.append(i + 1)
        i += 1
    return len(text), starts


def paren_close(text, open_index):
    return call_parts(text, open_index)[0]


def arg_spans(text, open_index):
    close, starts = call_parts(text, open_index)
    bounds = starts + [close]
    return list(zip(starts, bounds[1:]))


def literals_in_argument(text, start, end):
    """(index, content) of the copy literals in one argument. A
    positional argument is copy where its own expression holds a literal
    (directly, in a ternary, concatenated): a literal inside a nested
    call, closure or subscript belongs to that construct, and a trailing
    closure belongs to the views written inside it. A labelled argument
    is copy only when its label names copy AND the literal is its
    leading token."""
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
    depth = 0
    while i < end:
        ch = text[i]
        if ch == '"':
            lit = literal_at(text, i)
            if lit is None:
                break
            if depth == 0 and is_copy(lit[0]):
                found.append((i, lit[0]))
            i = lit[1] + 1
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        i += 1
    return found


def catalog_text():
    return strip_comments(CATALOG.read_text()) if CATALOG.exists() else ""


def catalog_entries():
    """(types, values, unparsed) for the catalog: types maps an entry
    name to "key" or "string"; values is (name, literal content) for the
    key and String constants; unparsed lists declarations the gate
    cannot type."""
    text = catalog_text()
    types, values, unparsed = {}, [], []
    for d in DECLARATION.finditer(text):
        kind, name = d.group(1), d.group(2)
        rest = text[d.end():]
        parsed = None
        if kind == "func":
            m = re.match(r"\s*\(", rest)
            signature = ""
            if m:
                close = paren_close(text, d.end() + m.end() - 1)
                signature = text[close + 1:]
            ret = re.match(r"\s*(?:throws\s+)?->\s*(LocalizedStringKey|String)\b", signature)
            if ret:
                parsed = "key" if ret.group(1) == "LocalizedStringKey" else "string"
        elif kind == "let":
            lit = None
            m = re.match(r"\s*(?::\s*String\s*)?=\s*\"", rest)
            if m:
                parsed = "string"
                lit = literal_at(text, d.end() + m.end() - 1)
            else:
                m = re.match(r"\s*(?::\s*LocalizedStringKey\s*)?=\s*LocalizedStringKey\s*\(", rest)
                if m:
                    at = d.end() + m.end()
                    if text[at:at + 1] == '"':
                        parsed = "key"
                        lit = literal_at(text, at)
            if lit:
                values.append((name, lit[0]))
        else:
            if re.match(r"\s*:\s*LocalizedStringKey\s*\{", rest):
                parsed = "key"
        if parsed is None:
            unparsed.append(name)
        else:
            types[name] = parsed
    return types, values, unparsed


def catalog_sections():
    """{entry name: title of the MARK section declaring it}."""
    section = ""
    owner = {}
    if CATALOG.exists():
        for line in CATALOG.read_text().split("\n"):
            m = re.match(r"\s*//\s*MARK:\s*-\s*(.+?)\s*$", line)
            if m:
                section = m.group(1)
            for d in DECLARATION.finditer(line):
                owner[d.group(2)] = section
    return owner


def scan_view_file(path, catalog_types):
    """Every inline-copy and type-mismatch violation in one view-layer
    file: (relative path, line, tag, detail, content)."""
    raw = path.read_text()
    text = strip_comments(raw)
    raw_lines = raw.split("\n")
    found = []
    seen = set()

    def record(index, tag, detail, content):
        if index in seen:
            return
        seen.add(index)
        line = line_of(text, index)
        if MARKER.search(raw_lines[line - 1]):
            return
        found.append((str(path.relative_to(ROOT)), line, tag, detail, content))

    def display_hits(match, name):
        for start, end in arg_spans(text, match.end() - 1):
            for index, content in literals_in_argument(text, start, end):
                record(index, "INLINE-COPY", name, content)

    views = "|".join(re.escape(c) for c in KEY_VIEWS)
    modifiers = "|".join(re.escape(c) for c in MODIFIER_CALLS)
    calls = "|".join(re.escape(c) for c in DISPLAY_CALLS)
    for m in re.finditer(r"(?<![\w.])(?:%s)\s*\(" % calls, text):
        display_hits(m, m.group(0)[:-1].strip())
    for m in re.finditer(r"\.(?:%s)\s*\(" % modifiers, text):
        display_hits(m, "." + m.group(0)[1:-1].strip())

    labels = "|".join(COPY_LABELS)
    for pattern, arrow in ((r"(?<![\w])(?:%s)\s*:\s*\"" % labels, ":"),
                           (r"\b(?:%s)\s*=\s*\"" % labels, " =")):
        for m in re.finditer(pattern, text):
            lit = literal_at(text, m.end() - 1)
            if lit and is_copy(lit[0]):
                name = re.split(r"[:=]", m.group(0))[0].strip()
                record(m.end() - 1, "INLINE-COPY", name + arrow, lit[0])
    for m in re.finditer(r"\breturn\s+\"", text):
        lit = literal_at(text, m.end() - 1)
        if lit and is_copy(lit[0]):
            record(m.end() - 1, "INLINE-COPY", "return", lit[0])

    # Prose backstop: everything the construct rules did not see.
    i = 0
    while True:
        i = text.find('"', i)
        if i < 0:
            break
        lit = literal_at(text, i)
        if lit is None:
            break
        if i not in seen and looks_like_prose(lit[0]):
            record(i, "SUSPECT-COPY", "prose", lit[0])
        i = lit[1] + 1

    # A String entry where SwiftUI takes a localization key.
    for pattern in (r"(?<![\w.])(?:%s)\s*\(" % views,
                    r"\.(?:%s)\s*\(" % modifiers):
        for m in re.finditer(pattern, text):
            spans = arg_spans(text, m.end() - 1)
            if not spans:
                continue
            start, end = spans[0]
            if re.match(r"\s*[A-Za-z_]\w*\s*:", text[start:end]):
                continue
            for ref in re.finditer(r"UIStrings\s*\.\s*(\w+)", text[start:end]):
                if catalog_types.get(ref.group(1)) == "string":
                    record(start + ref.start(), "TYPE-MISMATCH", m.group(0)[:-1].strip(),
                           "UIStrings." + ref.group(1))
    return found


def parameter_names(params):
    """The local name of each parameter in a parameter list."""
    names = []
    depth, parts, part = 0, [], ""
    i = 0
    while i < len(params):
        if params[i:i + 2] == "->":
            part += "->"
            i += 2
            continue
        ch = params[i]
        if ch in "([{<":
            depth += 1
        elif ch in ")]}>":
            if depth > 0:
                depth -= 1
        if ch == "," and depth == 0:
            parts.append(part)
            part = ""
        else:
            part += ch
        i += 1
    parts.append(part)
    for p in parts:
        m = re.match(r"\s*(?:(\w+)\s+)?(\w+)\s*:", p)
        if m:
            names.append(m.group(2))
    return names


def without_parameters(code):
    """The catalog's code (string text already blanked) with each
    function's parameter list, and each parameter's uses inside that
    function's body, blanked: a parameter that shares an entry's name is
    not a consumer of that entry."""
    out = list(code)
    for m in re.finditer(r"\bfunc\s+\w+(?:<[^<>]*>)?\s*\(", code):
        close = paren_close(code, m.end() - 1)
        body = code.find("{", close)
        if body == -1:
            continue
        end = paren_close(code, body)
        spans = [(m.end(), close)]
        spans += [(body + u.start(), body + u.end())
                  for n in parameter_names(code[m.end():close])
                  for u in re.finditer(r"\b%s\b" % re.escape(n), code[body:end])]
        for a, b in spans:
            for i in range(a, b):
                if out[i] != "\n":
                    out[i] = " "
    return "".join(out)


def dead_entries(types):
    """Catalog names with no consumer in Sources/ outside their own
    declaration. Another catalog entry referencing them counts; a
    function parameter that shares the name does not."""
    code = without_parameters(blank_string_text(catalog_text()))
    others = ""
    for path in sorted((ROOT / "Sources").rglob("*.swift")):
        if path != CATALOG:
            others += blank_string_text(strip_comments(path.read_text())) + "\n"
    dead = []
    for name in types:
        external = len(re.findall(r"UIStrings\s*\.\s*%s\b" % re.escape(name), others))
        internal = len(re.findall(r"\b%s\b" % re.escape(name), code)) - len(
            re.findall(r"\bstatic\s+(?:let|var|func)\s+%s\b" % re.escape(name), code))
        if external + internal == 0:
            dead.append(name)
    return dead


def static_index(values):
    """{literal text: [entry names]} for the static catalog values."""
    index = {}
    for name, content in values:
        if "\\(" not in content and is_copy(content):
            index.setdefault(content, []).append(name)
    return index


def brand_values():
    """{member: literal} for the String constants of enum Brand: the
    values a rebrand changes."""
    if not BRAND.exists():
        return {}
    text = strip_comments(BRAND.read_text())
    found = {}
    for d in DECLARATION.finditer(text):
        m = re.match(r'\s*(?::\s*String\s*)?=\s*"', text[d.end():])
        if m:
            lit = literal_at(text, d.end() + m.end() - 1)
            if lit and "\\(" not in lit[0]:
                found[d.group(2)] = lit[0]
    return found


def branded_text(values, brand):
    """[(entry name, text as it reads today)] for the catalog constants
    whose every interpolation is a Brand constant."""
    found = []
    for name, content in values:
        if "\\(" not in content:
            continue
        text = re.sub(r"\\\(\s*Brand\.(\w+)\s*\)",
                      lambda m: brand.get(m.group(1), "\x00"), content)
        if "\x00" not in text and "\\(" not in text:
            found.append((name, text))
    return found


def retyped_entries(content, index, branded, brand):
    """Catalog entries a test literal re-types: a static value under its
    own text; a brand-interpolated value as it reads today, in full or as
    a fragment that carries the brand's name. The brand's name on its own
    is not catalog copy: an identity lock compares it with the brand."""
    names = list(index.get(content, []))
    if content not in brand.values():
        named = any(value in content for value in brand.values())
        names += [n for n, text in branded
                  if content == text or (named and content in text)]
    return names


def fork_hostile_test_literals(values):
    """Assertions and probe lookups that re-type a catalog value as a
    literal: (relative path, line, content, entry names)."""
    brand = brand_values()
    branded = branded_text(values, brand)
    index = static_index(values)
    accessors = "|".join(re.escape(a) for a in PROBE_ACCESSORS)
    found = []
    for path in sorted(TESTS.rglob("*.swift")):
        raw = path.read_text()
        text = strip_comments(raw)
        raw_lines = raw.split("\n")
        regions = [
            (m.start(), paren_close(text, m.end() - 1))
            for m in ASSERTION.finditer(text)
        ]
        i = 0
        while True:
            i = text.find('"', i)
            if i < 0:
                break
            lit = literal_at(text, i)
            if lit is None:
                break
            content = lit[0]
            line = line_of(text, i)
            i = lit[1] + 1
            names = retyped_entries(content, index, branded, brand)
            if not names:
                continue
            asserted = any(a <= i and i <= b for a, b in regions)
            if not asserted and not re.search(accessors, raw_lines[line - 1]):
                continue
            if MARKER.search(raw_lines[line - 1]):
                continue
            found.append((str(path.relative_to(ROOT)), line, content, names))
    return found


def main():
    args = sys.argv[1:]
    quiet = "--quiet" in args
    args = [a for a in args if a != "--quiet"]
    section = None
    if "--section" in args:
        at = args.index("--section")
        section = args[at + 1]
        del args[at:at + 2]
    focus = args

    def in_focus(item):
        return not focus or any(f in item[0] for f in focus)

    missing = [p for p in required_paths() if not p.exists()]
    if missing:
        for p in missing:
            print("MISSING-FILE   %s  not found; a fork that moved it changes the path"
                  " in scripts/check-ui-strings.py" % p.relative_to(ROOT))
        print("check-ui-strings: FAIL (%d missing file%s)" % (
            len(missing), "" if len(missing) == 1 else "s"))
        return 1

    types, values, unparsed = catalog_entries()
    owners = catalog_sections()
    inline = []
    for path in view_files():
        inline.extend(scan_view_file(path, types))
    inline = [v for v in inline if in_focus(v)]
    dead = [
        (str(CATALOG.relative_to(ROOT)), 0, n) for n in dead_entries(types)
        if section is None or section in owners.get(n, "")
    ]
    hostile = [v for v in fork_hostile_test_literals(values) if in_focus(v)]
    if section is not None:
        unparsed = [n for n in unparsed if section in owners.get(n, "")]

    index = static_index(values)

    ok = not inline and not dead and not unparsed and not hostile
    if not quiet or not ok:
        for rel, line, tag, detail, content in sorted(inline):
            shown = content if len(content) <= 70 else content[:67] + "..."
            hint = "  = " + "|".join("UIStrings." + n for n in index.get(content, []))
            print("%-13s %s:%d  %s  \"%s\"%s" % (
                tag, rel, line, detail, shown, hint if content in index else ""))
        for name in unparsed:
            print("UNPARSED-ENTRY %s  UIStrings.%s is not a canonical declaration" % (
                str(CATALOG.relative_to(ROOT)), name))
        for rel, _, name in dead:
            print("DEAD-ENTRY    %s  UIStrings.%s has no consumer in Sources/" % (rel, name))
        for rel, line, content, names in sorted(hostile):
            print("TEST-LITERAL  %s:%d  re-types catalog value \"%s\"  = %s" % (
                rel, line, content, "|".join("UIStrings." + n for n in names)))

    counts = (
        sum(1 for v in inline if v[2] == "INLINE-COPY"),
        sum(1 for v in inline if v[2] == "SUSPECT-COPY"),
        sum(1 for v in inline if v[2] == "TYPE-MISMATCH"),
    )
    print("check-ui-strings: %s (%d inline, %d suspect, %d type, %d dead, %d unparsed,"
          " %d test literals)" % ("OK" if ok else "FAIL", counts[0], counts[1],
                                  counts[2], len(dead), len(unparsed), len(hostile)))
    return 0 if ok else 1


SELF_TEST_FIXTURES = {
    "Sources/OpenMountCore/Views/UIStrings.swift": r'''enum UIStrings {
    // MARK: - Shared
    static let save = LocalizedStringKey("Save")
    static let cancel = LocalizedStringKey("Cancel")
    static let quitTitle = "Quit Example"
    static let world = LocalizedStringKey("world")
    static let welcome = LocalizedStringKey("Welcome to \(Brand.appName)")
    static let savedNote = LocalizedStringKey("Only \(Brand.appName) can open saved drives.")
    static func greeting(_ name: String) -> LocalizedStringKey { "Hello \(name) and \(world)" }
    static func panelPrompt(_ n: Int) -> String { "Choose \(n) items" }
    static let unusedKey = LocalizedStringKey("Never shown")
    static let weird: LocalizedStringKey = "Explicit type"
    static var derived: LocalizedStringKey { LocalizedStringKey(quitTitle) }

    // MARK: - Other
    static let other = LocalizedStringKey("Other")
    static func withTuple(_ pair: (Int, Int)) -> LocalizedStringKey { "Pair \(pair.0)" }
    static let notALiteral = LocalizedStringKey(quitTitle)
    static let items = LocalizedStringKey("Items")
    static let pending = LocalizedStringKey("pending")
    static func itemCount(_ n: Int) -> LocalizedStringKey { "\(n == 1 ? "item (" : "items") pending" }
    static let account = LocalizedStringKey("Account")
    static func accountRows(_ account: Int) -> LocalizedStringKey { "\(account) drives" }
    static let hidden = LocalizedStringKey("Hidden entry")
    static let slashNote = LocalizedStringKey("Folder \\(hidden) now")
    static let literalOnly = LocalizedStringKey("Literal mention")
    static let afterArrow = LocalizedStringKey("After arrow")
    static func withClosure(_ fn: (Int) -> Int, _ afterArrow: Int) -> LocalizedStringKey { "\(fn(afterArrow))" }
}
''',
    "Sources/OpenMountCore/Views/Probe.swift": r'''struct P: View {
    private func returnedTitle() -> LocalizedStringKey {
        return "A returned title"
    }
    var body: some View {
        Text(UIStrings.save)
        Text(UIStrings.accountRows(2))
        Text(UIStrings.slashNote)
        Text(UIStrings.withClosure({ $0 }, 1))
        Text(returnedTitle())
        Text(verbatim: "Mounted")
        Text(UIStrings.quitTitle)
        Text(flag ? UIStrings.cancel : UIStrings.quitTitle)
        Text(UIStrings.panelPrompt(2))
        Button(UIStrings.greeting(name)) {}
        Button(UIStrings.cancel) { let local = "single" }
        Text(UIStrings.welcome)
            .help("Modifier help phrase")
        Text(UIStrings.savedNote)
        Text(UIStrings.withTuple((1, 2)))
        Text(UIStrings.itemCount(2))
        Text(UIStrings.derived)
        VStack { Text("inline words") }
        let title = flag ? "Ternary one" : "Ternary two"
        Text(title)
        Label("x", systemImage: "symbol.name")
        Image(systemName: "another.symbol")
        Text(paths.joined(separator: "/"))
        Text(home.appendingPathComponent("Library/Caches/rclone"))
        Text(items.map { "item \($0)" }.joined(separator: ", "))
        mountPath = "/Volumes/\(volumeName)"
        fuseRow(state: s, name: "FUSE-T (kext-less)")
        Log.app.info("Started with example count")
        Log.app.info("Log line allowed") // ui-strings:allow - log line, not user-facing
        Log.app.info("Marker needs a reason") // ui-strings:allow
        TextField("", text: $name)
        Toggle("", isOn: $flag)
        Window(UIStrings.quitTitle, id: "main")
        Text(verbatim: UIStrings.quitTitle)
    }
}
''',
    "Tests/OpenMountTests/ProbeTests.swift": r'''struct T {
    @Test func probe() {
        #expect(texts.contains("Save"))
        #expect(
            rows == ["Cancel"]
        )
        let saveButton = buttons.first { $0.labelText == "Save" }
        let binaries = fx.fakeBinaries(["Save": script])
        let unusedLabel = UIStrings.unusedKey.displayString
        #expect(drive?.name == "Save") // ui-strings:allow - fixture drive name
        #expect(ViewProbe.texts(in: view).contains("Never shown"))
        #expect(texts.contains("Quit Example"))
        #expect(texts.contains("Hello \(name)"))
        #expect(texts.contains("Welcome to Example"))
        #expect(texts.contains { $0.contains("Example can open saved") })
        #expect(Brand.appName == "Example")
    }
}
''',
    "Sources/OpenMount/App.swift": r'''struct OpenMountApp: App {
    var body: some Scene {
        Settings { }
    }
}
''',
    "Sources/OpenMountCore/MenuBarController.swift": r'''final class MenuBarController {
    func show() { let _ = "UIStrings.literalOnly" }
}
''',
    "Sources/OpenMountCore/Services/Brand.swift": r'''enum Brand {
    static let appName = "Example"
}
''',
}

# (argv, expected exit code, expected summary) for the fixtures above.
# Every count is pinned so a rule that goes blind fails loudly instead of
# quietly passing, and so is the exit code: a gate that prints FAIL and
# exits 0 fails no build. "items" and "pending" are dead, and only words
# inside itemCount's literal could hide them: a nested pluralization
# literal, and text after an interpolation whose nested literal holds an
# unbalanced parenthesis. "account" is dead as well: the parameter of
# accountRows that shares its name is not a consumer. So is "hidden",
# whose name appears only as literal text after an escaped backslash in
# slashNote. "literalOnly" is dead too (only named inside a string literal
# in MenuBarController.swift), and so is "afterArrow" (only used as a
# parameter following a closure `->` type in withClosure). The test literals
# are the five static re-types, "Welcome to
# Example" (a key that interpolates Brand.appName, as it reads today), the
# fragment "Example can open saved" of another such key, and not the last
# line: the brand's own value is compared with the brand, not with
# catalog copy.
SELF_TEST_CASES = [
    ([], 1, "FAIL (6 inline, 5 suspect, 3 type, 8 dead, 2 unparsed, 7 test literals)"),
    (["--section", "Shared"],
     1, "FAIL (6 inline, 5 suspect, 3 type, 1 dead, 1 unparsed, 7 test literals)"),
    (["--section", "Other"],
     1, "FAIL (6 inline, 5 suspect, 3 type, 7 dead, 1 unparsed, 7 test literals)"),
    (["--section", "Missing"],
     1, "FAIL (6 inline, 5 suspect, 3 type, 0 dead, 0 unparsed, 7 test literals)"),
    (["Tests"], 1, "FAIL (0 inline, 0 suspect, 0 type, 8 dead, 2 unparsed, 7 test literals)"),
    (["Probe.swift", "--section", "Shared"],
     1, "FAIL (6 inline, 5 suspect, 3 type, 1 dead, 1 unparsed, 0 test literals)"),
]
# Files whose absence must fail the gate.
SELF_TEST_MISSING = (
    "Sources/OpenMountCore/Views/UIStrings.swift",
    "Sources/OpenMountCore/Services/Brand.swift",
    "Sources/OpenMount/App.swift",
    "Sources/OpenMountCore/MenuBarController.swift",
)
# A tree without a violation: the OK path and the exit code 0.
SELF_TEST_CLEAN_FIXTURES = {
    "Sources/OpenMountCore/Views/UIStrings.swift": r'''enum UIStrings {
    // MARK: - Shared
    static let save = LocalizedStringKey("Save")
    static let eject = "Eject"
    static let interpolated = "Interpolated"
    static func greeting(_ name: String) -> LocalizedStringKey { "Hello \(name)" }
    static func nestedClosure(_ fn: ((Int) -> (Int, Int)), _ label: String) -> LocalizedStringKey { "\(fn(1).0) \(label)" }
}
''',
    "Sources/OpenMountCore/Views/Probe.swift": r'''struct P: View {
    var body: some View {
        Text(UIStrings.save)
        Text(UIStrings.greeting(name))
        Text(UIStrings.nestedClosure({ ($0, $0) }, name))
        NSMenuItem(UIStrings.eject)
        Text(verbatim: UIStrings.eject)
    }
}
''',
    "Sources/OpenMountCore/Services/Helper.swift": r'''enum Helper {
    static func format() -> String { "note: \(UIStrings.interpolated)" }
}
''',
    "Tests/OpenMountTests/ProbeTests.swift": r'''struct T {
    @Test func probe() {
        #expect(texts.contains(UIStrings.save.displayString))
    }
}
''',
    "Sources/OpenMount/App.swift": r'''struct OpenMountApp: App {
    var body: some Scene {
        Settings { }
    }
}
''',
    "Sources/OpenMountCore/MenuBarController.swift": r'''final class MenuBarController {
    func show() {}
}
''',
    "Sources/OpenMountCore/Services/Brand.swift": r'''enum Brand {
    static let appName = "Example"
}
''',
}
SELF_TEST_CLEAN_CASES = [
    ([], 0, "OK (0 inline, 0 suspect, 0 type, 0 dead, 0 unparsed, 0 test literals)"),
]
LISTED_TAGS = ("INLINE-COPY", "SUSPECT-COPY", "TYPE-MISMATCH", "UNPARSED-ENTRY",
               "DEAD-ENTRY", "TEST-LITERAL", "MISSING-FILE")


def self_test():
    """Run the gate over synthetic trees and compare the exit code and
    the summary of each case with what is pinned above."""
    import io
    import shutil
    import tempfile
    from contextlib import redirect_stdout

    paths = ("ROOT", "CATALOG", "BRAND", "TESTS", "APP", "MENU_BAR")
    saved = {name: globals()[name] for name in paths}
    argv_saved = sys.argv
    failures = []
    root = Path(tempfile.mkdtemp(prefix="check-ui-strings-"))

    def write_tree(fixtures):
        for rel, content in fixtures.items():
            path = root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)

    def run_gate(argv):
        """(exit code, output) of the gate over the tree in root."""
        globals().update({
            "ROOT": root,
            "CATALOG": root / "Sources/OpenMountCore/Views/UIStrings.swift",
            "BRAND": root / "Sources/OpenMountCore/Services/Brand.swift",
            "TESTS": root / "Tests/OpenMountTests",
            "APP": root / "Sources/OpenMount/App.swift",
            "MENU_BAR": root / "Sources/OpenMountCore/MenuBarController.swift",
        })
        sys.argv = ["check-ui-strings.py"] + argv + ["--quiet"]
        out = io.StringIO()
        with redirect_stdout(out):
            code = main()
        return code, out.getvalue().strip()

    def check(label, argv, want_code, want, listed):
        code, got = run_gate(argv)
        if code != want_code or not got.endswith(want):
            failures.append("%s\n    want: exit %d, %s\n    got:  exit %d, %s" % (
                label, want_code, want, code, got.split("\n")[-1]))
        # A gate that fails lists what it found, also with --quiet; one
        # that passes prints its summary only.
        if listed and not any(tag in got for tag in LISTED_TAGS):
            failures.append("%s\n    want: the violations listed\n    got:  %s" % (label, got))
        if not listed and "\n" in got:
            failures.append("%s\n    want: the summary line only\n    got:  %s" % (label, got))

    try:
        write_tree(SELF_TEST_FIXTURES)
        for argv, want_code, want in SELF_TEST_CASES:
            check("argv %s" % argv, argv, want_code, want, listed=True)
        for rel in SELF_TEST_MISSING:
            (root / rel).unlink()
            check("%s removed" % rel, [], 1, "FAIL (1 missing file)", listed=True)
            write_tree({rel: SELF_TEST_FIXTURES[rel]})
        shutil.rmtree(root, ignore_errors=True)
        root = Path(tempfile.mkdtemp(prefix="check-ui-strings-"))
        write_tree(SELF_TEST_CLEAN_FIXTURES)
        for argv, want_code, want in SELF_TEST_CLEAN_CASES:
            check("clean tree, argv %s" % argv, argv, want_code,
                  "check-ui-strings: " + want, listed=False)
    finally:
        globals().update(saved)
        sys.argv = argv_saved
        shutil.rmtree(root, ignore_errors=True)
    if failures:
        for failure in failures:
            print("SELF-TEST FAIL " + failure)
    print("check-ui-strings self-test: %s (%d cases)" % (
        "FAIL" if failures else "OK",
        len(SELF_TEST_CASES) + len(SELF_TEST_MISSING) + len(SELF_TEST_CLEAN_CASES)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(self_test() if "--self-test" in sys.argv[1:] else main())
