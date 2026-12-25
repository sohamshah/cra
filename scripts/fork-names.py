#!/usr/bin/env python3 -I
"""Finds text that would show Cra's name, site or mark in Blas (docs/blas.md, "The name").

    scripts/fork-names.py            fails on a text that says Cra and has no reason in Tests/fork-names.tsv
    scripts/fork-names.py <App.app>  also reads a built app: Info.plist, the helpers' names, the AppleScript dictionary

L10n puts the fork's name in every text it looks up. What is left is a literal that nothing looks up: it goes through
ForkIdentity, or Tests/fork-names.tsv says why it keeps Cra's name. A merge from upstream that adds one fails here.
"""
import importlib.util
import os
import plistlib
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIST = os.path.join(ROOT, "Tests", "fork-names.tsv")
CRAS = re.compile(r"\b(?:Cra|CRA|Crab)\b|crabrowser\.app|crabrowser/cra|discord\.gg|cra-mark")
# Named where it is written: ForkIdentity's helpers, and a function that names what it is given.
NAMED = re.compile(r"\bone:\s*$|\b(?:ForkIdentity\.named|(?:MCPCommandLine\.)?own|SiteLinks\.tagged|Failure|Subcommand|Report)\((?:[^()\"]*?(?:\w+:\s*)?)$")
# What looks up the text it is given: L10n's calls, and a view, a row or a modifier with a title.
LOOKS_UP = re.compile(r"(?:\bL10n\.\w+|\b[A-Z]\w+|\.\w+|detail:|title:)\s*\(?\s*(?:\"[^\"]*\",\s*)?$")
# Nobody reads these in the app: the log, a crash's last words, a scenario's readout.
LOGGED = re.compile(r"\b(?:CraLog\.\w+|NSLog|os_log|print|debugPrint|fatalError|precondition\w*|assert\w*|fputs|note|log)\((?:String\(format:\s*)?$")
# Chromium's own protocol for Cra (engine/chromium): method names, not words.
METHOD = re.compile(r"^Cra\.[a-z]\w*$")
SKIPPED = re.compile(r"/Mobile/|/App/AppDelegate\+DebugURL|/SettingsIndex\+Entries\.swift$|/TestGesture\.swift$")


def l10n():
    spec = importlib.util.spec_from_file_location("l10n", os.path.join(ROOT, "scripts/l10n.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def swift_files():
    for folder in ("Sources", "Packages/CraCore/Sources/CraCore"):
        for path, folders, names in os.walk(os.path.join(ROOT, folder)):
            folders.sort()
            for name in sorted(names):
                file = os.path.relpath(os.path.join(path, name), ROOT)
                if name.endswith(".swift") and not SKIPPED.search("/" + file):
                    yield file


def reasons():
    """{file: {text or *: why}}"""
    found = {}
    with open(LIST, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            if line.startswith("#") or not line.strip():
                continue
            parts = line.rstrip("\n").split("\t")
            if len(parts) != 3 or not parts[2]:
                sys.exit(f"Tests/fork-names.tsv:{n}: file, text (or *) and why, with tabs between")
            found.setdefault(parts[0], {})[parts[1]] = parts[2]
    return found


def sources():
    words = l10n()
    looked_up = set(words.keys())
    known, used, problems = reasons(), set(), []
    for file in swift_files():
        code = words.strip_comments(words.read_text(os.path.join(ROOT, file)))
        for at, literal, before in words.literals(code):
            if literal.startswith('"""'):
                text = literal[3:-3]
            else:
                text = words.key_of(literal)
            own = re.sub(r"\\\(.*?\)", "", text)
            if not CRAS.search(own) or METHOD.match(text):
                continue
            if (text in looked_up or text.replace("%%lld", "%lld") in looked_up) and LOOKS_UP.search(before):
                continue
            line_start = code.rfind("\n", 0, at) + 1
            if NAMED.search(before) or LOGGED.search(before) or "CraLog." in code[line_start:at] or "NSLog(" in code[line_start:at]:
                continue
            here = known.get(file, {})
            short = re.sub(r"\s+", " ", text).strip()[:90]
            key = next((k for k in (short, "*") if k in here), None)
            if key:
                used.add((file, key))
                continue
            problems.append(f"{file}:{code.count(chr(10), 0, at) + 1}: \"{short}\" says Cra in Blas: use ForkIdentity.named(…), "
                            "or list it in Tests/fork-names.tsv with its reason")
    for file, texts in known.items():
        for text in texts:
            if (file, text) not in used:
                problems.append(f"Tests/fork-names.tsv: nothing in {file} needs \"{text}\"")
    return problems


def app(path):
    problems, contents = [], os.path.join(path, "Contents")
    shown = re.compile(r"UsageDescription$|^(CFBundleName|CFBundleDisplayName|CFBundleURLName|CFBundleTypeName|UTTypeDescription|"
                       r"NSMenuItem|default|NSHumanReadableCopyright|CFBundleGetInfoString)$")

    def walk(value, place, reads):
        if isinstance(value, dict):
            for k, v in value.items():
                walk(v, f"{place} ▸ {k}", reads or bool(shown.search(k)))
        elif isinstance(value, list):
            for v in value:
                walk(v, place, reads)
        elif reads and isinstance(value, str) and CRAS.search(value):
            problems.append(f"{place}: {value}")

    plists = [os.path.join(contents, "Info.plist")]
    for folder, _, names in os.walk(os.path.join(contents, "Helpers")):
        plists += [os.path.join(folder, n) for n in names if n == "Info.plist"]
    for p in plists:
        with open(p, "rb") as f:
            walk(plistlib.load(f), os.path.relpath(p, path), False)
    with open(os.path.join(contents, "Resources/Cra.sdef"), encoding="utf-8") as f:
        for m in re.finditer(r'\b(?:title|description)="([^"]*)', f.read()):
            if CRAS.search(m[1]):
                problems.append(f"Cra.sdef: {m[1][:80]}")
    with open(os.path.join(contents, "Info.plist"), "rb") as f:
        if "SUFeedURL" in plistlib.load(f):
            problems.append("Info.plist has Cra's update feed")
    return problems


def main():
    problems = sources() + (app(sys.argv[1]) if len(sys.argv) > 1 else [])
    for p in problems:
        print("fork-names:", p, file=sys.stderr)
    if problems:
        return 1
    print("fork-names: every text that says Cra goes by the fork's name, or has a reason not to")
    return 0


if __name__ == "__main__":
    sys.exit(main())
