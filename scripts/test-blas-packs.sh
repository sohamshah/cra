#!/bin/bash
# scripts/blas-packs.py on small made-up packs: the name in every kind of language, the icon, the drawings, the stylesheet
# on each page, the edits inside the pages' scripts, and a second run that changes nothing. It needs no engine.
set -euo pipefail
cd "$(dirname "$0")/.."
DIR="$(mktemp -d "${TMPDIR:-/tmp}/blas-packs.XXXXXX")"
trap 'rm -rf "$DIR"' EXIT
python3 -I - "$PWD" "$DIR" <<'PY'
import glob, gzip, hashlib, importlib.util, os, re, struct, sys, zlib

root, folder = sys.argv[1:]
spec = importlib.util.spec_from_file_location("blas_packs", os.path.join(root, "scripts/blas-packs.py"))
packs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packs)


def same(what, found, expected):
    if found != expected:
        sys.exit(f"FAIL {what}\n  found    {found!r}\n  expected {expected!r}")


def refused(what, work, words):
    try:
        work()
    except packs.Problem as problem:
        if words not in str(problem):
            sys.exit(f"FAIL {what}: says {problem}")
        return
    sys.exit(f"FAIL {what}: was not refused")


def pack(name, resources, aliases=()):
    """A pack as Chromium writes it. An alias is (id, place of the resource it shares)."""
    path = os.path.join(folder, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    values = [(id, v if isinstance(v, bytes) else v.encode()) for id, v in sorted(resources.items())]
    at, table = 12 + 6 * (len(values) + 1) + 4 * len(aliases), []
    for id, value in values:
        table.append(struct.pack("<HI", id, at))
        at += len(value)
    with open(path, "wb") as f:
        f.write(struct.pack("<IBxxxHH", 5, 1, len(values), len(aliases)) + b"".join(table) + struct.pack("<HI", 0, at)
                + b"".join(struct.pack("<HH", *a) for a in aliases) + b"".join(v for _, v in values))
    return path


def read(path):
    with open(path, "rb") as f:
        return f.read()


def text(path, id):
    return packs.unpacked(packs.Pack(path).resources[id]).decode()


def picture(colour, side=16):
    row = b"\0" + bytes(colour) * side
    return packs.png([(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 6, 0, 0, 0)), (b"IDAT", zlib.compress(row * side)), (b"IEND", b"")])


# A pack that is read and written again is the same file, aliases and all, and a broken one is refused.
path = pack("round.pak", {1: "one", 2: gzip.compress(b"two", mtime=0), 9: b""}, [(4, 1), (5, 2)])
before = read(path)
same("a pack written again", packs.Pack(path).bytes(), before)
same("saving without a change", packs.Pack(path).save(), False)
longer = packs.Pack(path)
longer.resources[1] = b"longer than it was"
same("saving a change", longer.save(), True)
same("a resource after a longer one", text(path, 2), "two")
same("the aliases after a change", packs.Pack(path).aliases, struct.pack("<HHHH", 4, 1, 5, 2))
for what, data, words in [("another version", struct.pack("<I", 4) + before[4:], "version 5"), ("a pack cut short", before[:-1], "match its data"),
                          ("a pack cut inside its table", before[:20], "ends inside")]:
    with open(path, "wb") as f:
        f.write(data)
    refused(what, lambda: packs.Pack(path), words)

# The name, with the endings that a language puts on it. Addresses, ids and other words stay.
for lang, old, new in [
    ("en", "Cra can't reach https://cra.app/cra-help", "Blas can't reach https://cra.app/cra-help"), ("en", "Crash of a Crayon", "Crash of a Crayon"),
    ("en", "About Chromium", "About Blas"), ("en", "Chromium OS", "Chromium OS"), ("en", "Open in Chr&omium", "Open in &Blas"),
    ("fi", "Craissa", "Blasissa"), ("hu", "Craot", "Blast"), ("hu", "Craban", "Blasban"), ("hr", "Craov", "Blasov"), ("de", "Cras", "Blas’"), ("sv", "Cras", "Blas"),
    ("ko", "Cra을", "Blas를"), ("ko", "Cra의", "Blas의"), ("cs", "v Chromiu", "v Blasu"), ("hi", "क्रोमियम", "Blas"), ("tr", "Cra'dan", "Blas'tan"),
]:
    same(f"the name in {lang}: {old}", packs.renamed(old, lang), new)
    same(f"the name in {lang} again: {new}", packs.renamed(new, lang), new)
for lang, old, new in [("en", "Chrome's highest", "Blas's highest"), ("fi", "Chromen", "Blasin"), ("sl", "Chromovo", "Blasovo"), ("cs", "Chromu", "Blasu"),
                       ("hr", "Chromeovu", "Blasovu"), ("tr", "Chrome'un", "Blas'ın"), ("ja", "Chrome の", "Blas の")]:
    same(f"this browser called Chrome in {lang}", packs.renamed_chrome(old, lang), new)

HOLDERS, CREDIT, OFFER = "The Cra Authors", "Cra is made possible by the Chromium open source project", "Turn it on to get Chrome's highest level of security"
english = {1: "Cra", 2: HOLDERS, 3: "Copyright {0,date,y} The Cra Authors", 4: CREDIT, 5: OFFER, 6: gzip.compress(b"Quit Cra", mtime=0), 7: "Chrome Web Store"}
pack("Resources/en.lproj/locale.pak", english)
pack("Resources/fi.lproj/locale.pak", {**english, 1: "Craissa", 5: "Chromen"})
resources = os.path.join(folder, "Resources")
packs.in_parallel = lambda work, items, *more: [work(item, *more) for item in items]  # a worker can't load this text
packs.name_packs(resources)
named = os.path.join(resources, "en.lproj/locale.pak")
same("the texts of a pack", [text(named, id) for id in range(1, 8)], [
    "Blas", "Blas Labs and The Cra Authors", "Copyright {0,date,y} Blas Labs and The Cra Authors", "Blas is made possible by the Chromium open source project",
    "Turn it on to get Blas's highest level of security", "Quit Blas", "Chrome Web Store"])
same("a compressed text stays compressed", packs.Pack(named).resources[6][:2], packs.GZIP)
same("a declined name in a pack", text(os.path.join(resources, "fi.lproj/locale.pak"), 1), "Blasissa")
before = read(named)
packs.name_packs(resources)
same("naming a pack again", read(named), before)

# The icon: Cra's own bytes become the app's, and a small sign in Google's blue gets the muted tone.
cra = {png: side for png, side in packs.cra_icons().items()}
some, blue, photo = next(iter(cra)), picture((66, 133, 244, 255)), picture((66, 133, 244, 255), 80)
packs.app_icons = lambda icns, sizes: {side: picture((172, 89, 58, 255), side) for side in sizes}
for name in ("resources.pak", "chrome_100_percent.pak", "chrome_200_percent.pak"):
    pack(f"Resources/{name}", {1: some, 2: blue, 3: photo})
with open(os.path.join(resources, "product_logo_32.png"), "wb") as f:
    f.write(next(png for png, side in cra.items() if side == 32))
packs.draw_icons(resources, "")
drawn = packs.Pack(os.path.join(resources, "chrome_100_percent.pak")).resources
same("Cra's icon", drawn[1], picture((172, 89, 58, 255), cra[some]))
same("a blue sign", tuple(packs.png_pixels(drawn[2])[2][0][:3]), packs.SIGN)
same("a larger blue picture", drawn[3], photo)
before = [read(p) for p in sorted(glob.glob(resources + "/*.p*"))]
packs.draw_icons(resources, "")
same("drawing the icons again", [read(p) for p in sorted(glob.glob(resources + "/*.p*"))], before)

# The drawings: blue becomes clay, other colours stone, red stays, and a small sign or Google's logo is left alone.
drawing = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {} 170"><path fill="#1a73e8"/><path fill="{}"/><path fill="#dc4040"/></svg>'
toned = packs.in_blas_tones(drawing.format(300, "#34a853"))
red, green, clue = (int(packs.HEX.findall(toned)[0][i:i + 2], 16) for i in (0, 2, 4))
same("blue in a drawing becomes warm", red > green > clue, True)
same("green and red in a drawing", ("34a853" in toned.lower(), "#dc4040" in toned), (False, True))
same("a drawing's second time", packs.in_blas_tones(toned), None)
same("a small sign", packs.in_blas_tones(drawing.format(24, "#34a853")), None)
same("Google's logo", packs.in_blas_tones(drawing.format(300, "#fbbc05")), None)

# The font as WOFF: every table is there and unpacks to what the font has.
font = read(os.path.join(packs.FONTS, "BlasSlip-Text.ttf"))
for kerned in (True, False):
    woff = packs.web_font("BlasSlip-Text.ttf", kerned)
    same("the length a web font says it has", struct.unpack_from(">I", woff, 8)[0], len(woff))
    tables = [struct.unpack_from(">4sIIII", woff, 44 + 20 * i) for i in range(struct.unpack_from(">H", woff, 12)[0])]
    same("the kerning of a web font", b"GPOS" in [t[0] for t in tables], kerned)
    for tag, at, small, length, _ in tables:
        body = woff[at:at + small]
        body = body if small == length else zlib.decompress(body)
        same(f"the font's table {tag.decode()}", body in font and len(body) == length, True)

# The pages: the look goes to the end of md_colors.css, pages without that file get a link to it, error pages a style inside.
seat = picture((0, 0, 0, 255), 9)
packs.FONT_PLACE = hashlib.sha256(seat).hexdigest()
page = '<!doctype html>\n<html $i18n{{webuiRefresh2026}}><head>{}<link rel="stylesheet" href="own.css"></head><body>{}</body></html>'
link = '<link rel="stylesheet" href="chrome://resources/css/md_colors.css">'
pages = {100 + i: page.format(link, f'<script src="{script}"></script>') for i, script in enumerate(packs.PAGES.values())}
plain = {200 + i: page.format("", mark if mark[0] == "<" else f"<script {mark}></script>") for i, mark in enumerate(packs.PLAIN_PAGES.values())}
error = "<!doctype html>\n<html><head><style>body { --primary-button-fill-color: blue; }</style></head><body><div id=\"main-frame-error\"></div></body></html>"
everything = {
    10: "/* Copyright 2023 The Chromium Authors\n * A licence. */\n\nhtml {\n  --md-background-color: white;\n}\n", 11: seat,
    12: '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="' + packs.CORNER + ' 5"/></svg>',
    **pages, **plain, 300: error, 301: page.format("", "someone else's page"),
}
path = pack("Resources/resources.pak", everything)
packs.tone_drawings(resources)
packs.dress_pages(resources)
look = text(path, 10)
same("Chromium's own part of the stylesheet", look.startswith(everything[10]), True)
same("Blas's part of the stylesheet", (look.count(packs.STYLE_START), "--blas-canvas: #F2EADF" in look, packs.FONT_ADDRESS in look), (1, True, True))
same("a file named in the stylesheet that no page could load", re.findall(r"url\((?!data:|//resources/)[^)]*\)", look), [])
same("the font's place", packs.Pack(path).resources[11][:4], b"wOFF")
same("the corner of a dark page", 'aria-label="Fossil"' in text(path, 12), True)
same("Chromium's newer design on a page", "<html webui-refresh-2026>" in text(path, 100), True)
same("the link on a plain page", [text(path, id).count(link) for id in plain], [1] * len(plain))
inside = text(path, 300)
same("the style in an error page", (inside.count('<style id="blas">'), inside.count("url(data:font/woff"), "chrome://" in inside), (1, inside.count("@font-face"), False))
same("a page that isn't on the list", text(path, 301), everything[301])
before = read(path)
packs.tone_drawings(resources)
packs.dress_pages(resources)
same("dressing the pages again", read(path), before)
for what, gone, words in [("history is gone", 100, "chrome://history"), ("the stylesheet is gone", 10, "md_colors.css"), ("the flags page is gone", 200, "chrome://flags"),
                          ("the page for no connection is gone", 300, "no connection"), ("the font's place is gone", 11, "place for the font")]:
    pack("Resources/resources.pak", {id: v for id, v in everything.items() if id != gone})
    refused(what, lambda: packs.dress_pages(resources), words)

# The edits inside the pages' scripts, each on a script that has just the texts the table names. They are a commit of their
# own, which may be dropped.
sys.path.insert(0, os.path.join(root, "scripts"))
if importlib.util.find_spec("blas_page_scripts"):
    import blas_page_scripts as scripts
    sign = ("0 0 9 9", "M1 1h7v7z")
    drawn = '<g id="chrome-product" viewBox="0 -960 960 960"><path d="M1.5-2 3"></path></g>'
    for name, mark in scripts.SCRIPTS.items():
        own = [mark, 'text==="Managed by Cra"'] + [drawn] * scripts.SIGNS.get(name, 0)
        for on, times, theirs, _ in scripts.EDITS + scripts.SHOWN:
            own += [theirs] * times if name in on.split() else []
        script = "\n".join(own)
        new = scripts.edited(name, script, sign)
        for on, times, theirs, ours in scripts.EDITS + scripts.SHOWN:
            if name in on.split():
                same(f"the script of {name}: {theirs}", (new.count(theirs), new.count(ours) >= times), (0, True))
        same(f"the length of the script of {name}, which V8's cache goes by", len(new) != len(script), True)
        same(f"what the script of {name} compares", 'text==="Managed by Cra"' in new and mark in new, True)
        same(f"the script of {name} again", scripts.edited(name, new, sign), new)
        try:
            scripts.edited(name, script + "\n" + own[-1], sign)
        except scripts.Unknown as problem:
            same(f"a text too many in the script of {name}", "expected" in str(problem), True)
        else:
            sys.exit(f"FAIL a text too many in the script of {name} went unseen")
    for _, _, theirs, ours in scripts.EDITS:
        same(f"code in the table: {theirs}", re.search(r"==|=>|\$\{|://|function|\breturn\b", theirs + ours), None)
    for _, _, theirs, ours in scripts.SHOWN:
        same(f"nothing but the name in: {theirs}", re.sub(r"\((this\.data\.controlledInfo\?\.text\|\|\"\")\)", r"\1", ours.replace("?" + scripts.RENAMED, "").replace(scripts.RENAMED, "")), theirs)
    scripts.EDITS = [("flag", 1, "x" * len(scripts.mark(sign)), "")]
    script = scripts.EDITS[0][2] + ".experiment-name"
    new = scripts.edited("flag", script, sign)
    same("edits that take away as much as the mark adds", (len(new) != len(script), scripts.edited("flag", new, sign)), (True, new))

# The colours are the look's (CraCore's BlasLook), and every text on every ground can be read: 4.5 to 1.
swift = read(os.path.join(root, "Packages/CraCore/Sources/CraCore/Design/BlasLook.swift")).decode()
tones = {}
for names, light, dark in re.findall(r'case ([.\w, ]+): \("(#\w{6})", "(#\w{6})"\)', swift):
    for name in names.replace(".", "").split(", "):
        tones["--blas-" + re.sub("([A-Z])", lambda m: "-" + m[1].lower(), name)] = light, dark
sheet = read(os.path.join(packs.STYLES, "palette.css")).decode()
light, dark = (dict(re.findall(r"(--blas-[\w-]+): (#\w{6});", part)) for part in sheet.split("prefers-color-scheme: dark"))
for name in light:
    same(f"the colour {name}", (light[name], dark.get(name)), tones.get(name))


def lightness(colour):
    parts = [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return sum(w * (c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) for w, c in zip((0.2126, 0.7152, 0.0722), parts))


for mode in (light, dark):
    for ink in ("ink", "muted", "accent"):
        for ground in ("canvas", "surface", "paper", "hover"):
            high, low = sorted((lightness(mode[f"--blas-{ink}"]), lightness(mode[f"--blas-{ground}"])), reverse=True)
            if (high + 0.05) / (low + 0.05) < 4.5:
                sys.exit(f"FAIL {ink} on {ground} is too weak: {(high + 0.05) / (low + 0.05):.2f}")
print("blas packs: passed")
PY
