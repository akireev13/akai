import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TARGETS = {
    "app": ("Akai/Localizable.xcstrings", ["Akai", "Shared"]),
    "watch": ("AkaiWatch/Localizable.xcstrings", ["AkaiWatch", "Shared"]),
}
SKIP_FILES = {"DemoMode.swift", "VoiceDemo.swift"}
LITERAL = r'"((?:[^"\\\n]|\\.)*)"'
CALLS = [
    r"\bText", r"\bButton", r"\bLabel", r"\bTextField", r"\bSecureField", r"\bToggle", r"\bPicker",
    r"\bNavigationLink", r"\bSection", r"\bMenu", r"\bCommandMenu", r"\bShareLink", r"\bLabeledContent",
    r"\bContentUnavailableView", r"\bLocalizedStringKey", r"\bLocalizedStringResource", r"\bString\(localized:",
    r"\.navigationTitle", r"\.help", r"\.accessibilityLabel", r"\.accessibilityHint", r"\.accessibilityValue",
    r"\.alert", r"\.confirmationDialog", r"\.badge", r"prompt:\s*Text",
]
PATTERN = re.compile(r"(?:" + "|".join(CALLS) + r")\(?\s*" + LITERAL)
INT_HINTS = ("count", "status", "number", "total", "remaining", "minutes", "seconds", "index", "limit")


def load(path):
    return json.loads((ROOT / path).read_text())


def save(path, catalog):
    (ROOT / path).write_text(json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


def release_lines(text):
    depth = 0
    debug = 0
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("#if"):
            depth += 1
            if debug == 0 and stripped.startswith("#if DEBUG"):
                debug = depth
            continue
        if stripped.startswith("#endif"):
            if debug == depth:
                debug = 0
            depth -= 1
            continue
        if stripped.startswith("#else") and debug == depth:
            debug = 0
            continue
        yield "" if debug else line


def interpolations(literal):
    parts = []
    i = 0
    while i < len(literal):
        if literal.startswith("\\(", i):
            depth = 1
            j = i + 2
            while j < len(literal) and depth:
                depth += {"(": 1, ")": -1}.get(literal[j], 0)
                j += 1
            parts.append((i, j, literal[i + 2:j - 1].strip()))
            i = j
        else:
            i += 1
    return parts


def keys_for(literal):
    parts = interpolations(literal)
    if not parts:
        return [literal.replace('\\"', '"').replace("\\\\", "\\")]
    out = [""]
    last = 0
    for start, end, expr in parts:
        text = literal[last:start]
        guess = ["%lld", "%@"] if any(expr.endswith(h) or h in expr.lower() for h in INT_HINTS) else ["%@", "%lld"]
        out = [o + text + g for o in out for g in guess]
        last = end
    return [o + literal[last:] for o in out]


def used(roots):
    found = {}
    for root in roots:
        for path in sorted((ROOT / root).rglob("*.swift")):
            if path.name in SKIP_FILES:
                continue
            text = "\n".join(release_lines(path.read_text()))
            for match in PATTERN.finditer(text):
                literal = match.group(1)
                if literal.strip():
                    found.setdefault(literal, set()).add(str(path.relative_to(ROOT)))
    return found


def check():
    problems = 0
    for name, (catalog_path, roots) in TARGETS.items():
        strings = load(catalog_path)["strings"]
        literals = used(roots)
        matched = set()
        print(f"== {name}: {catalog_path}, {len(strings)} keys, {len(literals)} literals in code")
        for literal, files in sorted(literals.items()):
            candidates = keys_for(literal)
            hit = next((k for k in candidates if k in strings), None)
            if hit is None:
                problems += 1
                print(f"MISSING  {candidates[0]!r}  ({', '.join(sorted(files))})")
                continue
            matched.add(hit)
            entry = strings[hit]
            if entry.get("shouldTranslate") is False:
                continue
            if "ru" not in entry.get("localizations", {}):
                problems += 1
                print(f"NO RU    {hit!r}")
        for key in sorted(set(strings) - matched):
            print(f"UNSEEN   {key!r}")
    print(f"{problems} problems (UNSEEN keys are only listed: they may be used in ways this script cannot see)")
    return problems


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def add(tsv):
    catalogs = {}
    for number, line in enumerate(Path(tsv).read_text().splitlines(), 1):
        if not line.strip():
            continue
        fields = line.split("\t")
        if len(fields) < 3:
            sys.exit(f"{tsv}:{number}: expected target, key, ru[, en]")
        target, key, ru = fields[:3]
        en = fields[3] if len(fields) > 3 and fields[3] else None
        names = list(TARGETS) if target == "both" else [target]
        for name in names:
            path = TARGETS[name][0]
            catalog = catalogs.setdefault(path, load(path))
            entry = catalog["strings"].setdefault(key, {})
            localizations = entry.setdefault("localizations", {})
            localizations["ru"] = unit(ru)
            if en:
                localizations["en"] = unit(en)
            print(f"{name}: {key!r} -> {ru!r}" + (f" (en {en!r})" if en else ""))
    for path, catalog in catalogs.items():
        save(path, catalog)


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else "check"
    if command == "check":
        sys.exit(1 if check() else 0)
    if command == "add" and len(sys.argv) == 3:
        add(sys.argv[2])
    else:
        sys.exit("usage: strings.py check | strings.py add <file.tsv>  (tsv: app|watch|both <TAB> key <TAB> ru [<TAB> en])")
