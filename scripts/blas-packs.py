#!/usr/bin/env python3 -I
"""Gives Chromium's own pages Blas's name, icon and look (docs/blas.md, "The engine's pages"). The engine comes built,
so this rewrites its resource packs inside the app: scripts/build.sh runs it before signing, for Blas only.

    scripts/blas-packs.py <Resources> <AppIcon.icns>    rewrites the packs in <Resources>, the framework's own folder
    scripts/blas-packs.py --check <Resources>           changes nothing, and fails on what still says Cra or shows its icon

A second run changes nothing. Only packs of version 5 are read; another version, or a pack that doesn't add up, stops it.
Code, ids and addresses are not touched. The credit to the Chromium project stays, and a copyright line keeps its holders.
"""
import base64
import colorsys
import concurrent.futures
import ctypes
import glob
import hashlib
import gzip
import os
import re
import struct
import subprocess
import sys
import tempfile
import zlib

NAME = "Blas"
COMPANY = "Blas Labs"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Cra's own icon as upstream put it into the engine, a file for each size.
CRA_ICONS = os.path.join(ROOT, "engine/chromium/branding/theme")
STYLES = os.path.join(ROOT, "resources/blas")
FONTS = os.path.join(ROOT, "resources/fonts")
BRAND = os.path.join(ROOT, "brand/blas")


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
# One sentence says Chrome for the browser itself, not for Google's store or service: the offer on the certificate page.
CHROMES = "Chrome's highest level of security"
CHROME = re.compile(r"Chrom(?:e([a-z\u00df-\u017f]+|\u0bae\u0bbf\u0ba9\u0bcd)?|u|ovo)(?![A-Za-z])")
CHROME_ENDINGS = {"fi": {"n": "in"}, "hr": {"ovu": "ovu"}, "ta": {"\u0bae\u0bbf\u0ba9\u0bcd": "-\u0b87\u0ba9\u0bcd"}}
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


def renamed_chrome(text, lang):
    """The sentence in which Chrome is this browser, in any language."""
    def word(m):
        endings = {**ENDINGS.get(lang, {}), **CHROME_ENDINGS.get(lang, {}), None: m[0].removeprefix("Chrom").removeprefix("e")}
        return NAME + endings.get(m[1], m[1])

    return CHROME.sub(word, text).replace("Blas'un", "Blas'\u0131n")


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
    """Which texts of the English pack credit the Chromium project, which name the copyright's holders, and which call
    this browser Chrome. The ids are the same in every language."""
    texts = {id: unpacked(v).decode("utf-8") for id, v in english.resources.items()}
    credits = {id for id, t in texts.items() if "open source project" in t and "Chromium" in t}
    holders = {id for id, t in texts.items() if "The Cra Authors" in t}
    if not credits or len(holders) != 2:
        raise Problem(f"{english.path}: expected the credit to Chromium and two lines with The Cra Authors, "
                      f"found {len(credits)} and {len(holders)}")
    chromes = {id for id, t in texts.items() if CHROMES in t or CHROMES.replace("Chrome", NAME) in t}
    if len(chromes) != 1:
        raise Problem(f"{english.path}: expected one text with \"{CHROMES}\", found {len(chromes)}")
    return credits, holders, chromes


def name_pack(path, credits, holders, chromes):
    """Names one language's pack: how many of its texts changed, and words that look like the name in a form not known."""
    pack, lang, changed, strange = Pack(path), language(path), 0, set()
    for id, value in pack.resources.items():
        if id in holders:
            text = value.decode("utf-8")
            new = text if COMPANY in text else with_company(text)
        elif id in chromes:
            text = unpacked(value).decode("utf-8")
            new = renamed_chrome(text, lang)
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


# The icons. Cra's are found by their bytes, which are those of the files the engine was built from.
PNG = b"\x89PNG\r\n\x1a\n"
# The one colour of a small sign, such as the clock that stands for the history page in the sidebar. It reads on a light
# and on a dark sidebar, and clay is only for what is selected: BlasLook's controlLine, between its light and dark values.
SIGN = (0x86, 0x75, 0x65)


def png_chunks(data):
    at = len(PNG)
    while at < len(data):
        size, kind = struct.unpack_from(">I4s", data, at)
        yield kind, data[at + 8:at + 8 + size]
        at += 12 + size


def png(chunks):
    return PNG + b"".join(struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
                          for kind, body in chunks)


def png_size(data):
    return struct.unpack_from(">II", data, 16)


def plain_png(data):
    """A PNG without what sips and iconutil write beside the picture."""
    return png([c for c in png_chunks(data) if c[0] in (b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND")])


# The passes of an interlaced picture: where each starts, and its steps, across and down.
ADAM7 = ((0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2))


def unfiltered(raw, at, stride, rows, samples):
    """The bytes of so many rows, each of which PNG stores as its difference from its neighbours in one of four ways."""
    above, out = bytes(stride), []
    for _ in range(rows):
        how, line = raw[at], bytearray(raw[at + 1:at + 1 + stride])
        for x in range(stride):
            left, corner = (line[x - samples], above[x - samples]) if x >= samples else (0, 0)
            up = above[x]
            if how == 1:
                line[x] = (line[x] + left) & 255
            elif how == 2:
                line[x] = (line[x] + up) & 255
            elif how == 3:
                line[x] = (line[x] + (left + up) // 2) & 255
            elif how == 4:
                guess = left + up - corner
                line[x] = (line[x] + min((left, up, corner), key=lambda v: abs(guess - v))) & 255
        above = bytes(line)
        out.append(above)
        at += stride + 1
    return out, at


def png_pixels(data):
    """Width, height and the pixels, each four bytes of RGBA, of a PNG with eight bits to a sample; None for another kind."""
    parts = list(png_chunks(data))
    width, height, depth, kind, _, _, interlaced = struct.unpack(">IIBBBBB", parts[0][1])
    samples = {3: 1, 4: 2, 6: 4}.get(kind)
    if depth != 8 or samples is None:
        return None
    named = {k: body for k, body in parts if k in (b"PLTE", b"tRNS")}
    palette, alpha = named.get(b"PLTE", b""), named.get(b"tRNS", b"")

    def rgba(v):
        if kind == 6:
            return bytes(v)
        if kind == 4:
            return bytes([v[0], v[0], v[0], v[1]])
        return palette[3 * v[0]:3 * v[0] + 3] + (alpha[v[0]:v[0] + 1] or b"\xff")

    raw, at, pixels = zlib.decompress(b"".join(body for k, body in parts if k == b"IDAT")), 0, [b""] * (width * height)
    for left, top, across, down in ADAM7 if interlaced else ((0, 0, 1, 1),):
        columns, rows = range(left, width, across), range(top, height, down)
        if not columns or not rows:
            continue
        lines, at = unfiltered(raw, at, len(columns) * samples, len(rows), samples)
        for y, line in zip(rows, lines):
            for i, x in enumerate(columns):
                pixels[y * width + x] = rgba(line[i * samples:(i + 1) * samples])
    return width, height, pixels


def google_blue(r, g, b):
    return b > 190 and b - r > 60 and g > 80


def toned(data):
    """A small sign drawn in Google's blue and nothing else, in Blas's tone; None for any other picture. A paler blue
    becomes a thinner tone."""
    width, height = png_size(data)
    if max(width, height) > 64 or width != height:
        return None
    image = png_pixels(data)
    if not image:
        return None
    pixels = image[2]
    solid = [p for p in pixels if p[3] > 200]
    if not solid or not all(google_blue(*p[:3]) for p in solid):
        return None
    ink = b"".join(bytes([*SIGN, p[3] * min(175, 255 - p[0]) // 175]) for p in pixels)
    rows = b"".join(b"\0" + ink[4 * y * width:4 * (y + 1) * width] for y in range(height))
    return png([(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)), (b"IDAT", zlib.compress(rows, 9)), (b"IEND", b"")])


def cra_icons():
    """The bytes of each of Cra's icons, and its size in pixels."""
    found = {}
    for path in glob.glob(os.path.join(glob.escape(CRA_ICONS), "**", "*.png"), recursive=True):
        with open(path, "rb") as f:
            data = f.read()
        found[data] = png_size(data)[0]
    if not found:
        raise Problem(f"{CRA_ICONS}: Cra's icons are not there")
    return found


def app_icons(icns, sizes):
    """The app's icon at each size: iconutil's own drawing where the file has one, or else the largest made smaller."""
    icons = {}
    with tempfile.TemporaryDirectory() as folder:
        iconset = os.path.join(folder, "a.iconset")
        subprocess.run(["iconutil", "-c", "iconset", "-o", iconset, icns], check=True, stdout=subprocess.DEVNULL)
        for path in glob.glob(os.path.join(iconset, "*.png")):
            with open(path, "rb") as f:
                data = f.read()
            icons[png_size(data)[0]] = path
        largest = icons[max(icons)]
        for size in sizes:
            if size not in icons:
                icons[size] = os.path.join(folder, f"{size}.png")
                subprocess.run(["sips", "-z", str(size), str(size), largest, "--out", icons[size]],
                               check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        out = {}
        for size in sizes:
            with open(icons[size], "rb") as f:
                out[size] = plain_png(f.read())
        return out


def only(pack, what, ids):
    if len(ids) != 1:
        raise Problem(f"{pack.path}: expected one {what}, found {len(ids)}")
    return ids[0]


# The drawings beside the texts, in Google's four colours. Blas has one hue: blue becomes clay, the rest becomes stone, and red
# stays, because it warns. So do the green and the yellow of a password check, which tell its result.
PAPER, INK, CLAY = (0xF8, 0xF0, 0xE4), (0x18, 0x15, 0x12), (0xAC, 0x59, 0x3A)
HEX = re.compile(r"#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})\b")
RESULTS = {"dc362e", "ffbb29", "1ea446"}
TONED = "<!-- Blas's tones -->"
# The browser's sign in the corner of a dark page is a drawing of its own, and is Chrome's in every Chromium.
CORNER, FOSSIL = "M5.225 10.265A6.996", "fossil-bone.svg"


def between(a, b, share):
    return "#%02X%02X%02X" % tuple(round(x + (y - x) * share) for x, y in zip(a, b))


def in_blas_tones(text):
    """A drawing in Blas's tones, or None for a small sign and for the logos of Chromium and Google."""
    size = re.search(r'<svg[^>]*?viewBox="[\d.]+[ ,]+[\d.]+[ ,]+([\d.]+)[ ,]+([\d.]+)"', text) or re.search(r'<svg[^>]*?\swidth="([\d.]+)"[^>]*?\sheight="([\d.]+)"', text)
    colours = {"".join(c * 2 for c in h) if len(h) == 3 else h for h in map(str.lower, HEX.findall(text))}
    if not size or not colours or TONED in text or float(size[1]) < 128 or "fbbc05" in colours or size[1] == size[2] and float(size[1]) <= 192:
        return None

    def tone(m):
        digits = m[1] if len(m[1]) == 6 else "".join(c * 2 for c in m[1])
        rgb = tuple(int(digits[i:i + 2], 16) for i in (0, 2, 4))
        light = (0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]) / 255
        hue, level, _ = colorsys.rgb_to_hls(*(c / 255 for c in rgb))
        if max(rgb) - min(rgb) >= 30:
            if hue < 20 / 360 or hue > 340 / 360:
                return m[0]
            if 190 / 360 < hue < 290 / 360:
                return between(CLAY, PAPER, 2 * level - 1) if level > 0.5 else between(INK, CLAY, 2 * level)
            if colours & RESULTS:
                return m[0]
        return between(INK, PAPER, light)

    return HEX.sub(tone, text) + TONED


def tone_drawings(resources):
    pack, count = Pack(os.path.join(resources, "resources.pak")), 0
    with open(os.path.join(BRAND, FOSSIL), encoding="utf-8") as f:
        fossil = f.read()
    corner = []
    for id, value in pack.resources.items():
        if value[:len(PNG)] == PNG or value[:2] == BROTLI:
            continue
        plain = unpacked(value)
        if not re.match(rb"\s*(<\?xml[^>]*>\s*)?(<!--.*?-->\s*)*<svg", plain, re.S):
            continue
        text = plain.decode("utf-8")
        if CORNER in text or text == fossil:
            corner.append(id)
            new = fossil
        else:
            new = in_blas_tones(text)
        if new and new != text:
            pack.resources[id] = packed(new.encode("utf-8"), value)
            count += 1
    only(pack, "sign for the corner of a dark page", corner)
    pack.save()
    return f"{count} drawings"


def draw_icons(resources, icns):
    cra, count, signs = cra_icons(), 0, 0
    blas = app_icons(icns, sorted(set(cra.values())))
    for name in ("resources.pak", "chrome_100_percent.pak", "chrome_200_percent.pak"):
        pack = Pack(os.path.join(resources, name))
        drawn = 0
        for id, value in pack.resources.items():
            if value[:len(PNG)] != PNG:
                continue
            if value in cra or value in blas.values():
                pack.resources[id] = blas[png_size(value)[0]]
                drawn += 1
            elif name != "resources.pak" and (sign := toned(value)):
                pack.resources[id] = sign
                signs += 1
        if not drawn:
            raise Problem(f"{pack.path}: none of the pictures is Cra's icon")
        count += drawn
        pack.save()
    loose = os.path.join(resources, "product_logo_32.png")
    with open(loose, "rb") as f:
        old = f.read()
    if old not in cra and old not in blas.values():
        raise Problem(f"{loose}: not Cra's icon")
    if old in cra:
        with open(loose, "wb") as f:
            f.write(blas[32])
    return f"{count + 1} icons and {signs} signs"


# The look. Chromium's pages load md_colors.css before anything of theirs, so Blas's stylesheet goes at its end.
STYLE_START, STYLE_END = "\n/* Blas */\n", "\n/* Blas ends */\n"
SHARED_STYLE = re.compile(rb"\A/\* Copyright[^*]*\*(?:[^/*][^*]*\*)*/\s*html \{[^}]*--md-background-color: ")
# The pages that must be there, by the script each one runs.
PAGES = {
    "history": "history.js", "settings": "settings.js", "extensions": "extensions.js", "downloads": "downloads.js",
    "bookmarks": "bookmarks.js", "password-manager": "password_manager.js", "print": "print_preview.js",
}
# Pages that people open too, but that load only the shared fonts. They get a link to md_colors.css.
PLAIN_PAGES = {
    "flags": "<flags-app>", "version": 'src="about_version.js"', "crashes": 'src="crashes.js"', "components": 'src="components.js"',
    "chrome-urls": "<chrome-urls-app>", "policy": 'src="policy.js"', "inspect": 'src="inspect.js"', "net-export": 'src="net_export.js"',
}
SHARED_LINK = '<link rel="stylesheet" href="chrome://resources/css/md_colors.css">\n'
# The pages in place of a page name their colours alike, and one of them says that there is no connection.
ERROR_PAGE, NO_CONNECTION = "--primary-button-fill-color:", 'id="main-frame-error"'
ERROR_STYLE = re.compile(r'<style id="blas">.*?</style>', re.S)
# These pages take a font only from chrome://resources, which has none, and a pack cannot add an address. So the font gets
# the place of a picture that no page uses, a black check mark for boxes from before 2020.
FONT_ADDRESS = "//resources/images/checkbox_black.png"
FONT_PLACE = "0725206e62ea1f1bb9243d746c1a42c6c9f8c399c2c816dcdd7f8d7df8b9c558"
# Chromium's own switch for its newer design. It gives each part a colour by name, which pages.css then sets.
SWITCHES = {"$i18n{webuiRefresh2026}": "webui-refresh-2026"}


def web_font(name, kerned=True):
    """A font as WOFF: its tables, each pressed on its own. Without its kerning, three quarters of it, it is small enough
    to be written into a page."""
    with open(os.path.join(FONTS, name), "rb") as f:
        data = f.read()
    count = struct.unpack_from(">H", data, 4)[0]
    tables = [struct.unpack_from(">4sIII", data, 12 + 16 * i) for i in range(count)]
    tables = [t for t in tables if kerned or t[0] != b"GPOS"]
    at, directory, body = 44 + 20 * len(tables), [], []
    for tag, checksum, start, length in tables:
        plain = data[start:start + length]
        small = min(zlib.compress(plain, 9), plain, key=len)
        directory.append(struct.pack(">4sIIII", tag, at, len(small), length, checksum))
        body.append(small + bytes(-len(small) % 4))
        at += len(body[-1])
    full = 12 + 16 * len(tables) + sum(t[3] + (-t[3] % 4) for t in tables)
    return struct.pack(">4s4sIHHIHHIIIII", b"wOFF", data[:4], at, len(tables), 0, full, 1, 0, 0, 0, 0, 0, 0) + b"".join(directory + body)


def style(name, font):
    """One of Blas's stylesheets with the palette before it, without the notes for its editors. font gives a font's address,
    and a drawing is written in."""
    def drawing(m):
        with open(os.path.join(BRAND, m[1]), "rb") as f:
            return "url(data:image/svg+xml;base64," + base64.b64encode(f.read()).decode() + ")"

    texts = []
    for file in ("palette.css", name):
        with open(os.path.join(STYLES, file), encoding="utf-8") as f:
            texts.append(f.read())
    text = re.sub(r"\n{2,}", "\n", re.sub(r"/\*.*?\*/", "", "".join(texts), flags=re.S)).strip()
    text = re.sub(r"url\((blas-[\w-]+\.svg)\)", drawing, text)
    return re.sub(r"url\((BlasSlip-\w+)\.woff\)", lambda m: f"url({font(m[1])})", text)


def written_in(name):
    """A font's address that is the font itself, for a page that can load nothing. It goes without its kerning."""
    return "data:font/woff;base64," + base64.b64encode(web_font(name + ".ttf", kerned=False)).decode()


def dressed(text, look):
    """A stylesheet with Blas's at its end, in place of the one from an earlier run."""
    return text.split(STYLE_START)[0] + STYLE_START + look + STYLE_END


def dress_pages(resources):
    pack = Pack(os.path.join(resources, "resources.pak"))
    texts = {id: unpacked(v) for id, v in pack.resources.items() if v[:len(PNG)] != PNG and v[:2] != BROTLI}
    shared = only(pack, "md_colors.css", [id for id, text in texts.items() if SHARED_STYLE.match(text)])
    place = only(pack, "place for the font", [
        id for id, v in pack.resources.items() if v[:4] == b"wOFF" or v[:len(PNG)] == PNG and hashlib.sha256(v).hexdigest() == FONT_PLACE
    ])
    html = {id: text.decode("utf-8") for id, text in texts.items() if re.match(rb"\s*<!doctype html", text, re.I)}
    for page, script in PAGES.items():
        if not any(f'src="{script}"' in text and "css/md_colors.css" in text for text in html.values()):
            raise Problem(f"{pack.path}: chrome://{page} is not there, or no longer loads md_colors.css")

    def put(id, text):
        pack.resources[id] = packed(text.encode("utf-8"), pack.resources[id])

    put(shared, dressed(texts[shared].decode("utf-8"), style("pages.css", lambda name: FONT_ADDRESS)))
    pack.resources[place] = web_font("BlasSlip-Text.ttf")
    plain = set()
    for page, mark in PLAIN_PAGES.items():
        plain.add(only(pack, f"page for chrome://{page}", [id for id, text in html.items() if mark in text]))
    errors = {id for id, text in html.items() if ERROR_PAGE in text}
    if not any(NO_CONNECTION in html[id] for id in errors):
        raise Problem(f"{pack.path}: the page for no connection is not there")
    error_style = f'<style id="blas">{style("errors.css", written_in)}</style>'
    pages = 0
    for id, text in html.items():
        new = text
        if id in errors:
            new = ERROR_STYLE.sub("", new).replace("</head>", error_style + "</head>", 1)
        elif id in plain and SHARED_LINK not in new:
            new = new.replace('<link rel="stylesheet"', SHARED_LINK + '<link rel="stylesheet"', 1)
        elif "css/md_colors.css" not in text:
            continue
        for switch, attribute in SWITCHES.items():
            new = new.replace(switch, attribute)
        if new != text:
            put(id, new)
        pages += 1
    pack.save()
    return f"{pages} pages, {len(errors)} of them in place of a page"


def edit_scripts(resources):
    """The few edits inside the pages' scripts (scripts/blas_page_scripts.py)."""
    sys.path.insert(0, os.path.join(ROOT, "scripts"))
    import blas_page_scripts as scripts
    with open(os.path.join(BRAND, FOSSIL), encoding="utf-8") as f:
        drawing = f.read()
    sign = re.search(r'viewBox="([^"]*)"', drawing)[1], re.search(r'<path[^>]* d="([^"]*)"', drawing)[1]
    pack, count = Pack(os.path.join(resources, "resources.pak")), 0
    texts = {id: unpacked(v) for id, v in pack.resources.items() if v[:len(PNG)] != PNG}
    for name, mark in scripts.SCRIPTS.items():
        id = only(pack, f"script of {name}", [id for id, text in texts.items() if mark.encode() in text])
        text = texts[id].decode("utf-8")
        try:
            new = scripts.edited(name, text, sign)
        except scripts.Unknown as problem:
            raise Problem(f"{pack.path}: {problem}") from None
        if new != text:
            pack.resources[id] = packed(new.encode("utf-8"), pack.resources[id])
            count += 1
    pack.save()
    return f"{count} scripts"


def left_in(path):
    """What in a language's pack still says Cra, but for the lines that name the copyright's holders."""
    found = []
    for id, value in Pack(path).resources.items():
        text = unpacked(value).decode("utf-8", "replace")
        if COMPANY not in text and CRA.search(text):
            found.append(f"{os.path.basename(os.path.dirname(path))} {id}: {text[:90]}")
    return found


def check(resources):
    found, cra = sum(in_parallel(left_in, language_packs(resources)[0]), []), cra_icons()
    for path in glob.glob(os.path.join(glob.escape(resources), "*.pak")):
        found += [f"{os.path.basename(path)} {id}: Cra's icon" for id, value in Pack(path).resources.items() if value in cra]
    with open(os.path.join(resources, "product_logo_32.png"), "rb") as f:
        return found + (["product_logo_32.png: Cra's icon"] if f.read() in cra else [])


def main(arguments):
    checks = "--check" in arguments
    given = [a for a in arguments if not a.startswith("--")]
    if len(given) != (1 if checks else 2) or not os.path.isdir(given[0]):
        print(__doc__, file=sys.stderr)
        return 2
    resources = os.path.abspath(given[0])
    try:
        if checks:
            found = check(resources)
            for line in found:
                print("blas-packs:", line, file=sys.stderr)
            if not found:
                print("blas-packs: nothing says Cra but the copyright lines, and no picture is its icon")
            return 1 if found else 0
        print("blas-packs: named", name_packs(resources))
        print("blas-packs: drew", draw_icons(resources, given[1]))
        print("blas-packs: toned", tone_drawings(resources))
        print("blas-packs: dressed", dress_pages(resources))
        print("blas-packs: edited", edit_scripts(resources))
    except Problem as problem:
        print("blas-packs:", problem, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
