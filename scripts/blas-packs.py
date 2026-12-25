#!/usr/bin/env python3 -I
"""Gives Chromium's own pages Blas's name (docs/blas.md, "The engine's pages"). The engine comes built,
so this rewrites its resource packs inside the app: scripts/build.sh runs it before signing, for Blas only.

    scripts/blas-packs.py <Resources>            rewrites the packs in <Resources>, the framework's own folder
    scripts/blas-packs.py --check <Resources>    changes nothing, and fails on what still says Cra

A second run changes nothing. Only packs of version 5 are read; another version, or a pack that doesn't add up, stops it.
Code, ids and addresses are not touched. The credit to the Chromium project stays, and a copyright line keeps its holders.
"""
import concurrent.futures
import ctypes
import glob
import gzip
import os
import re
import struct
import sys

NAME = "Blas"
COMPANY = "Blas Labs"


class Problem(Exception):
    pass


# The packs. Chromium's data_pack.cc: a version, the text's encoding, two counts, then (id, offset) for each resource and
# one more that marks the end, then (id, index) for each id that shares another's data, then the data.
class Pack:
    def __init__(self, path):
        self.path = path
        with open(path, "rb") as f:
            self.data = data = f.read()
        if len(data) < 12 or struct.unpack_from("<I", data)[0] != 5:
            raise Problem(f"{path}: not a pack of version 5")
        self.encoding, count, aliases = struct.unpack_from("<BxxxHH", data, 4)
        table = 12 + 6 * (count + 1) + 4 * aliases
        if len(data) < table:
            raise Problem(f"{path}: the pack ends inside its table")
        entries = [struct.unpack_from("<HI", data, 12 + 6 * i) for i in range(count + 1)]
        self.aliases = data[12 + 6 * (count + 1):table]
        ids, offsets = [e[0] for e in entries[:-1]], [e[1] for e in entries]
        if offsets[0] != table or offsets[-1] != len(data) or offsets != sorted(offsets) or ids != sorted(set(ids)):
            raise Problem(f"{path}: the pack's table doesn't match its data")
        self.end = entries[-1][0]
        self.resources = {id: data[offsets[i]:offsets[i + 1]] for i, id in enumerate(ids)}
        for i in range(aliases):
            if struct.unpack_from("<HH", self.aliases, 4 * i)[1] >= count:
                raise Problem(f"{path}: an alias names a resource that isn't there")

    def bytes(self):
        """The pack as a file. The resources keep their order, which the aliases count by."""
        at = 12 + 6 * (len(self.resources) + 1) + len(self.aliases)
        table = [struct.pack("<IBxxxHH", 5, self.encoding, len(self.resources), len(self.aliases) // 4)]
        for id, value in self.resources.items():
            table.append(struct.pack("<HI", id, at))
            at += len(value)
        return b"".join([*table, struct.pack("<HI", self.end, at), self.aliases, *self.resources.values()])

    def save(self):
        """Writes the pack when something in it changed. Whether it did."""
        new = self.bytes()
        if new == self.data:
            return False
        with open(self.path + ".new", "wb") as f:
            f.write(new)
        os.replace(self.path + ".new", self.path)
        self.data = new
        return True


GZIP, BROTLI = b"\x1f\x8b", b"\x1e\x9b"


def unpacked(value):
    """A resource's own bytes. Chromium looks at the first two to tell how a resource is compressed, as here."""
    if value[:2] == GZIP:
        return gzip.decompress(value)
    if value[:2] == BROTLI:
        # Two bytes of mark, six of length, then the stream, which macOS can read (COMPRESSION_BROTLI) and Python can't.
        size = int.from_bytes(value[2:8], "little")
        library = ctypes.CDLL("/usr/lib/libcompression.dylib")
        library.compression_decode_buffer.restype = ctypes.c_size_t
        library.compression_decode_buffer.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_size_t,
                                                      ctypes.c_void_p, ctypes.c_int]
        out = ctypes.create_string_buffer(size + 1)
        if library.compression_decode_buffer(out, size + 1, value[8:], len(value) - 8, None, 0xB02) != size:
            raise Problem("a brotli resource can't be read")
        return out.raw[:size]
    return value


def packed(text, like):
    """`text` stored as `like` was, but gzip for brotli, which Python can't write."""
    return gzip.compress(text, 9, mtime=0) if like[:2] in (GZIP, BROTLI) else text


# The name. Upstream wrote Cra for Chromium inside words too ("Craissa" was "Chromiumissa"), so an ending comes with it.
# Blas ends in a consonant as Chromium does, and most endings fit it as they are.
def same(endings):
    return {e: e for e in endings.split()}


SOUTH_SLAVIC = same("a u om ov ova ove ovem ovega ovemu ovi ovih ovim ovo ovog ovoj ovom ovu")
ENDINGS = {
    "hr": SOUTH_SLAVIC,
    "sl": SOUTH_SLAVIC,
    "fi": same("ia iin iksi illa ille ilta in ina isi issa ista"),
    "et": same("i iga iks il ile ilt ini is isse ist it"),
    "hu": {**same("ba ban ból hoz nak on ra ról tól"), "ot": "t", "mal": "szal", "ja": "a"},
    "da": {"s": "’"},
    "nb": {"s": "’"},
    "de": {"s": "’"},
    "sv": {"s": ""},
    "te": {"e": ""},  # a slip in Chromium's own Telugu
}
# Korean's particles depend on whether the name ends in a vowel, as Blas does when it is read there.
KOREAN = {"을": "를", "은": "는", "과": "와", "으로": "로", "이나": "나", "이라": "라", "이며": "며", "이": "가"}
# Czech and Slovak decline Chromium's stem, so upstream's rule didn't see these.
CZECH = {"cs": {"a": "u", "u": "u", "em": "em"}, "sk": {"a": "u", "u": "e", "om": "om"}}
WORD = re.compile(r"(?<![A-Za-z])(?:Cra|Chromium(?!\s?OS))([a-z\u00df-\u017f]*)(['’]\w+|을|은|과|으로|이나|이라|이며|이)?")
# The name with a menu's access key inside it, which upstream's rule didn't see.
KEYED = re.compile(r"C(?=[a-z]*&)&?h?&?r?&?o?&?m?&?i?&?u?&?m")
# Other words that begin with the name's letters.
OTHERS = ("Crash", "Crayon", "Cratim", "Craft", "Crack", "Cram")
CRA = re.compile(r"(?<![A-Za-z])Cra(?![a-z])")


def language(path):
    """A pack's language, from its folder: hr of hr_FEMININE.lproj."""
    return os.path.basename(os.path.dirname(path)).split(".")[0].split("_")[0]


def renamed(text, lang, strange=None, credit=False):
    """A text with Blas for the browser's name. In a `credit` Chromium is the project, which keeps its name."""
    endings = ENDINGS.get(lang, {})

    def word(m):
        ending, after = m[1], m[2] or ""
        if credit and m[0].startswith("Chromium"):
            return m[0]
        if ending and ending not in endings:
            if strange is not None and not m[0].startswith(OTHERS):
                strange.add(f"{lang}: {m[0]}")
            return m[0]
        if lang == "tr" and after:
            after = after[0] + ("t" + after[2:] if after[1] == "d" else after[1:]).replace("u", "ı")
        return NAME + endings.get(ending, "") + KOREAN.get(after, after)

    if "&" in text:
        text = KEYED.sub(lambda m: "&Chromium" if m[0].replace("&", "") == "Chromium" else m[0], text)
    text = WORD.sub(word, text)
    if not credit:
        if lang in CZECH:
            text = re.sub(r"\bChromi(a|u|em|om)\b", lambda m: NAME + CZECH[lang].get(m[1], m[1]), text)
        if lang == "hi":
            text = text.replace("क्रोमियम", NAME)
    return text


def with_company(text):
    """A line that names the copyright's holders, with this fork's beside them: MIT keeps The Cra Authors in it."""
    if "The Cra Authors" in text:
        return text.replace("The Cra Authors", COMPANY + " and The Cra Authors")
    if "„Cra“ autoriams" in text:
        return text.replace("„Cra“", COMPANY + " ir „Cra“")
    year = "{0,date,y}"
    if year in text and not re.search(r"\w[^{]*Cra", text[:text.index(year)]):
        return re.sub(re.escape(year) + r"[\s.–-]*", lambda m: m[0] + COMPANY + ", ", text, count=1)
    return re.sub(r"^((?:Copyright )?)", lambda m: m[1] + COMPANY + ", ", text)


def kinds(english):
    """Which texts of the English pack credit the Chromium project, and which name the copyright's holders. The ids are
    the same in every language."""
    texts = {id: unpacked(v).decode("utf-8") for id, v in english.resources.items()}
    credits = {id for id, t in texts.items() if "open source project" in t and "Chromium" in t}
    holders = {id for id, t in texts.items() if "The Cra Authors" in t}
    if not credits or len(holders) != 2:
        raise Problem(f"{english.path}: expected the credit to Chromium and two lines with The Cra Authors, "
                      f"found {len(credits)} and {len(holders)}")
    return credits, holders


def name_pack(path, credits, holders):
    """Names one language's pack: how many of its texts changed, and words that look like the name in a form not known."""
    pack, lang, changed, strange = Pack(path), language(path), 0, set()
    for id, value in pack.resources.items():
        if id in holders:
            text = value.decode("utf-8")
            new = text if COMPANY in text else with_company(text)
        else:
            body = unpacked(value)
            if not re.search("Cra|Chromi|C[a-z]*&|क्रोमियम".encode(), body):
                continue
            text = body.decode("utf-8")
            new = renamed(text, lang, strange, id in credits)
        if new != text:
            pack.resources[id] = packed(new.encode("utf-8"), value)
            changed += 1
    pack.save()
    return changed, strange


def language_packs(resources):
    packs = sorted(glob.glob(os.path.join(glob.escape(resources), "*.lproj", "locale.pak")))
    english = os.path.join(resources, "en.lproj", "locale.pak")
    if english not in packs:
        raise Problem(f"{resources}: no English pack (en.lproj/locale.pak)")
    return packs, english


def in_parallel(work, items, *more):
    with concurrent.futures.ProcessPoolExecutor(min(8, len(items))) as pool:
        return list(pool.map(work, items, *([m] * len(items) for m in more), chunksize=4))


def name_packs(resources):
    packs, english = language_packs(resources)
    results = in_parallel(name_pack, packs, *kinds(Pack(english)))
    for word in sorted(set().union(*(strange for _, strange in results))):
        print(f"blas-packs: is this the browser's name? {word} (scripts/blas-packs.py, ENDINGS or OTHERS)", file=sys.stderr)
    return f"{sum(n for n, _ in results)} texts in {len(packs)} language packs"


def left_in(path):
    """What in a language's pack still says Cra, but for the lines that name the copyright's holders."""
    found = []
    for id, value in Pack(path).resources.items():
        text = unpacked(value).decode("utf-8", "replace")
        if COMPANY not in text and CRA.search(text):
            found.append(f"{os.path.basename(os.path.dirname(path))} {id}: {text[:90]}")
    return found


def check(resources):
    return sum(in_parallel(left_in, language_packs(resources)[0]), [])


def main(arguments):
    checks = "--check" in arguments
    folders = [a for a in arguments if not a.startswith("--")]
    if len(folders) != 1 or not os.path.isdir(folders[0]):
        print(__doc__, file=sys.stderr)
        return 2
    resources = os.path.abspath(folders[0])
    try:
        if checks:
            found = check(resources)
            for line in found:
                print("blas-packs:", line, file=sys.stderr)
            if not found:
                print("blas-packs: nothing says Cra but the copyright lines")
            return 1 if found else 0
        print("blas-packs: named", name_packs(resources))
    except Problem as problem:
        print("blas-packs:", problem, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
