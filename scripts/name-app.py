#!/usr/bin/env python3 -I
"""Puts another name where macOS shows Cra's, in an app built under that name (scripts/build.sh, CRA_APP_NAME): the texts of
Info.plist (why it asks for a permission, what its links and files are) and the AppleScript dictionary. Identifiers, URL
schemes, class names and file names stay.
    scripts/name-app.py <App.app> <name>
"""
import os
import plistlib
import re
import sys

SHOWN = re.compile(r"UsageDescription$|^(CFBundleURLName|CFBundleTypeName|UTTypeDescription|NSMenuItem|default)$")
CRA = re.compile(r"\bCra\b")


def renamed(value, name, shown=False):
    """`value` with `name` for Cra in the texts under a key macOS shows."""
    if isinstance(value, dict):
        return {k: renamed(v, name, shown or bool(SHOWN.search(k))) for k, v in value.items()}
    if isinstance(value, list):
        return [renamed(v, name, shown) for v in value]
    return CRA.sub(name, value) if shown and isinstance(value, str) else value


def main(app, name):
    plist = os.path.join(app, "Contents/Info.plist")
    with open(plist, "rb") as f:
        info = plistlib.load(f)
    with open(plist, "wb") as f:
        plistlib.dump(renamed(info, name), f, sort_keys=False)
    sdef = os.path.join(app, "Contents/Resources/Cra.sdef")
    with open(sdef, encoding="utf-8") as f:
        text = f.read()
    with open(sdef, "w", encoding="utf-8") as f:
        f.write(re.sub(r'(\b(?:title|description)=")([^"]*)', lambda m: m[1] + CRA.sub(name, m[2]), text))


if __name__ == "__main__":
    main(*sys.argv[1:3])
