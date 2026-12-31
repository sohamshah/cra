#!/usr/bin/env python3
"""Writes the SHA-256 of a published engine file into scripts/fetch-engine.sh (scripts/publish-engine.sh runs it).

pin-engine.py RELEASE CPU FILE. The other CPU's fingerprint stays while the release is the same and is emptied for a new
release, so fetch-engine.sh refuses that CPU until its file is published too."""
import hashlib
from pathlib import Path
import re
import sys

FETCH = Path(__file__).resolve().parent / "fetch-engine.sh"


def pinned(text, release, cpu, digest):
    if cpu not in ("arm64", "x64"):
        raise ValueError(f"No such CPU: {cpu}")
    before = re.search(r'^PINNED_RELEASE="(.*)"$', text, re.M)
    if before is None:
        raise ValueError("fetch-engine.sh has no PINNED_RELEASE line")
    values = {"PINNED_RELEASE": release, "SHA256_" + cpu: digest}
    if before.group(1) != release:
        values["SHA256_" + ("x64" if cpu == "arm64" else "arm64")] = ""
    for name, value in values.items():
        text, count = re.subn(rf'^{name}=".*"$', f'{name}="{value}"', text, flags=re.M)
        if count != 1:
            raise ValueError(f"fetch-engine.sh has {count} {name} lines")
    return text


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("Usage: pin-engine.py RELEASE CPU FILE")
    release, cpu, file = sys.argv[1:]
    with open(file, "rb") as source:
        digest = hashlib.file_digest(source, "sha256").hexdigest() if hasattr(hashlib, "file_digest") else hashlib.sha256(source.read()).hexdigest()
    FETCH.write_text(pinned(FETCH.read_text(), release, cpu, digest))
    print(f"scripts/fetch-engine.sh: {release} {cpu} is {digest}")
