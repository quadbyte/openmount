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

4. FORK-NEUTRAL TESTS. An assertion or probe lookup that re-types a
   catalog value as a literal breaks when a fork rebrands, so it
   compares against the catalog constant (TEST-LITERAL). A value that
   interpolates a Brand constant is matched as it reads today, in full
   or as a fragment that carries the brand's name. Not matched: the
   brand's name on its own (an identity lock compares it with the
   brand), and a value that interpolates anything other than Brand
   constants, which has no fixed text.

Exceptions: a genuine non-copy literal that a rule flags takes a
trailing `// ui-strings:allow - <reason>` (the reason is required).
Test references do not count as consumers.

Usage:
    python3 scripts/check-ui-strings.py                 everything
    python3 scripts/check-ui-strings.py --quiet         summary only
    python3 scripts/check-ui-strings.py --self-test     pin the rules on
        a synthetic tree (run by scripts/test.sh before the real check)
    python3 scripts/check-ui-strings.py --section TITLE PATH ...
        lists only violations under PATH (a path fragment, matched
        anywhere in the file name) and dead or unparsed entries declared
        in the catalog MARK section whose title contains TITLE. The exit
        code reflects that scope only.

Exit 1 on any (in-scope) violation.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Sources/OpenMountCore/Views/UIStrings.swift"
BRAND = ROOT / "Sources/OpenMountCore/Services/Brand.swift"
TESTS = ROOT / "Tests/OpenMountTests"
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
    "name",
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


def dead_entries(types):
    """Catalog names with no consumer in Sources/ outside their own
    declaration (another catalog entry referencing them counts)."""
    code = blank_string_text(catalog_text())
    others = ""
    for path in sorted((ROOT / "Sources").rglob("*.swift")):
        if path != CATALOG:
            others += strip_comments(path.read_text())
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

    if not quiet:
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
    ok = not inline and not dead and not unparsed and not hostile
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
}
''',
    "Sources/OpenMountCore/Views/Probe.swift": r'''struct P: View {
    var body: some View {
        Text(UIStrings.save)
        Text(UIStrings.quitTitle)
        Text(flag ? UIStrings.cancel : UIStrings.quitTitle)
        Text(UIStrings.panelPrompt(2))
        Button(UIStrings.greeting(name)) {}
        Button(UIStrings.cancel) { let local = "single" }
        Text(UIStrings.welcome)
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
    "Sources/OpenMountCore/Services/Brand.swift": r'''enum Brand {
    static let appName = "Example"
}
''',
}

# (argv, expected summary) for the fixtures above. Every count is pinned
# so a rule that goes blind fails loudly instead of quietly passing.
# "items" and "pending" are dead, and only words inside itemCount's literal
# could hide them: a nested pluralization literal, and text after an
# interpolation whose nested literal holds an unbalanced parenthesis.
# The test literals are the five static re-types, "Welcome to Example"
# (a key that interpolates Brand.appName, as it reads today), the fragment
# "Example can open saved" of another such key, and not the last line: the
# brand's own value is compared with the brand, not with catalog copy.
SELF_TEST_CASES = [
    ([], "FAIL (3 inline, 5 suspect, 3 type, 4 dead, 2 unparsed, 7 test literals)"),
    (["--section", "Shared"],
     "FAIL (3 inline, 5 suspect, 3 type, 1 dead, 1 unparsed, 7 test literals)"),
    (["--section", "Other"],
     "FAIL (3 inline, 5 suspect, 3 type, 3 dead, 1 unparsed, 7 test literals)"),
    (["--section", "Missing"],
     "FAIL (3 inline, 5 suspect, 3 type, 0 dead, 0 unparsed, 7 test literals)"),
    (["Tests"], "FAIL (0 inline, 0 suspect, 0 type, 4 dead, 2 unparsed, 7 test literals)"),
    (["Probe.swift", "--section", "Shared"],
     "FAIL (3 inline, 5 suspect, 3 type, 1 dead, 1 unparsed, 0 test literals)"),
]


def self_test():
    """Run the gate over a synthetic tree and compare the summary of
    each case with SELF_TEST_CASES."""
    import io
    import shutil
    import tempfile
    from contextlib import redirect_stdout

    saved = (ROOT, CATALOG, BRAND, TESTS, sys.argv)
    root = Path(tempfile.mkdtemp(prefix="check-ui-strings-"))
    failures = []
    try:
        for rel, content in SELF_TEST_FIXTURES.items():
            path = root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        globals()["ROOT"] = root
        globals()["CATALOG"] = root / "Sources/OpenMountCore/Views/UIStrings.swift"
        globals()["BRAND"] = root / "Sources/OpenMountCore/Services/Brand.swift"
        globals()["TESTS"] = root / "Tests/OpenMountTests"
        for argv, want in SELF_TEST_CASES:
            sys.argv = ["check-ui-strings.py"] + argv + ["--quiet"]
            out = io.StringIO()
            with redirect_stdout(out):
                main()
            got = out.getvalue().strip()
            if not got.endswith(want):
                failures.append("argv %s\n    want: %s\n    got:  %s" % (argv, want, got))
    finally:
        globals()["ROOT"], globals()["CATALOG"], globals()["BRAND"], globals()["TESTS"] = saved[:4]
        sys.argv = saved[3]
        shutil.rmtree(root, ignore_errors=True)
    if failures:
        for failure in failures:
            print("SELF-TEST FAIL " + failure)
    print("check-ui-strings self-test: %s (%d cases)" % (
        "FAIL" if failures else "OK", len(SELF_TEST_CASES)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(self_test() if "--self-test" in sys.argv[1:] else main())
