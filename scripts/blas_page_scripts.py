"""What the stylesheets in resources/blas can't reach on the engine's pages: styles written inside a component's script, a
few words and a sign. scripts/blas-packs.py uses this.

Only values of CSS, words that a person reads and one drawing are here. No line may change what a script does: no
condition, id, address or check, and not the meaning of a warning. Each line says which pages have the text and how often,
and a new engine that writes it otherwise stops the build. Without this file the pages are whole, with Chromium's round
buttons and fields.
"""
import hashlib
import re

# The script of each page, by a text that only that script has.
SCRIPTS = {
    "history": 'return"history-side-bar"',
    "settings": 'return"settings-ui"',
    "dialogs": 'return"settings-clear-browsing-data-dialog"',  # the part of settings that loads later
    "extensions": 'return"extensions-manager"',
    "downloads": 'return"downloads-manager"',
    "bookmarks": 'return"bookmarks-app"',
    "passwords": 'return"password-manager-app"',
    "flags": "#flagsTemplate{",
    "flag": ".experiment-name::before",
    "button": "[getCrHiddenStyleLit()],css`:host{--cr-button-background-color:",  # for the pages that share it, as flags
}
MAIN = "history settings extensions downloads bookmarks passwords"
MENUS = "history settings extensions bookmarks passwords"
FIELDS = "settings extensions bookmarks passwords"
SWITCHES = "settings extensions passwords"

# Pages, how often in each, Chromium's text, Blas's text.
EDITS = [
    # Square edges: buttons, the rows of a menu, the search field, switches, fields, lists to choose from, notes, chips.
    (MAIN + " button", 1, "var(--cr-button-border-color));border-radius:100px;", "var(--cr-button-border-color));border-radius:0;"),
    (MENUS, 1, "border-end-end-radius:100px;border-start-end-radius:100px;", "border-end-end-radius:0;border-start-end-radius:0;"),
    (MENUS, 1, "border-start-start-radius:10px;border-end-start-radius:10px}", "border-start-start-radius:0;border-end-start-radius:0}"),
    (MAIN, 1, "--cr-toolbar-search-field-border-radius:100px}", "--cr-toolbar-search-field-border-radius:2px}"),
    (SWITCHES, 1, "border:var(--cr-toggle-bar-border);border-radius:50px;", "border:var(--cr-toggle-bar-border);border-radius:2px;"),
    (SWITCHES, 1, "var(--cr-toggle-unchecked-button-color);border-radius:50%;", "var(--cr-toggle-unchecked-button-color);border-radius:1px;"),
    (FIELDS, 1, "border-radius:var(--cr-input-border-radius,4px);", "border-radius:var(--cr-input-border-radius,0);"),
    (FIELDS, 1, "--cr-input-border-radius:8px 8px}", "--cr-input-border-radius:0}"),
    (FIELDS, 1, "--cr-input-border-radius:8px;", "--cr-input-border-radius:0;"),
    ("history settings dialogs extensions passwords", 1, "var(--cr-fallback-color-neutral-outline));border-radius:8px;box-sizing:border-box;",
     "var(--cr-fallback-color-neutral-outline));border-radius:0;box-sizing:border-box;"),
    (MAIN, 1, "background:var(--cr-toast-background);border-radius:8px;", "background:var(--cr-toast-background);border-radius:0;"),
    ("history dialogs", 1, "--cr-chip-border-radius:8px;", "--cr-chip-border-radius:0;"),
    ("settings", 1, "border-radius:24px;", "border-radius:0;"),
    ("settings", 1, "background-color:var(--cr-card-background-color);border-radius:12px;", "background-color:var(--cr-card-background-color);border-radius:0;"),
    ("settings", 1, "background-color:var(--google-blue-50);border-radius:8px;", "background-color:var(--google-blue-50);border-radius:0;"),
    ("dialogs", 1, "--dbd-container-border-radius:12px;", "--dbd-container-border-radius:0;"),
    ("dialogs", 1, "--dbd-container-stacked-border-radius:4px;", "--dbd-container-stacked-border-radius:0;"),
    ("dialogs", 1, "--cr-dialog-border-radius:12px;", "--cr-dialog-border-radius:2px;"),
    ("dialogs", 1, "--cr-menu-border-radius:12px}", "--cr-menu-border-radius:2px}"),
    ("dialogs", 1, "var(--cr-fallback-color-neutral-container));border-radius:12px;", "var(--cr-fallback-color-neutral-container));border-radius:0;"),
    ("dialogs", 1, "var(--cr-fallback-color-surface));border:0;border-radius:12px;", "var(--cr-fallback-color-surface));border:0;border-radius:2px;"),
    ("flags", 1, "border:1px solid transparent;border-radius:3px;", "border:1px solid var(--blas-control-line);border-radius:2px;"),
    ("flag", 1, "textarea,input{background:var(--input-background);border-radius:3px;", "textarea,input{background:var(--input-background);border-radius:2px;"),
    ("passwords", 2, "--cr-input-border-radius:10px;", "--cr-input-border-radius:0;"),
    ("passwords", 2, ";border-radius:10px;", ";border-radius:0;"),
    ("passwords", 1, "border-radius:25px;", "border-radius:0;"),
    # Weight says which of the two fonts a text is in: 500 for what names a part, 400 for what is read, as a page's title.
    (MAIN, 1, "font:inherit;font-size:12px;font-weight:500;", "font:inherit;font-size:12px;font-weight:400;"),
    (MAIN, 1, "flex:1;font-size:12px;font-weight:500;", "flex:1;font-size:12px;font-weight:400;"),
    ("history", 1, "white-space:nowrap;font-size:12px;font-weight:500}", "white-space:nowrap;font-size:12px;font-weight:400}"),
    # Strong words inside such a text: 499 is the strongest that is still in the Mac's font.
    ("history", 1, "--search-highlight-hit-color:none;font-weight:700}", "--search-highlight-hit-color:none;font-weight:499}"),
    ("downloads", 1, "#file-name{font-weight:bold}", "#file-name{font-weight:499}"),
    ("passwords", 1, ".bold-text{font-weight:bold}", ".bold-text{font-weight:499}"),
    # And the titles over the parts of a page.
    ("settings dialogs", 1, "font-size:108%;font-weight:400;", "font-size:108%;font-weight:500;"),
    ("settings", 1, "font-size:0.88rem;font-weight:400;", "font-size:0.88rem;font-weight:500;"),
    ("settings", 1, "font-size:153.85%;font-weight:400;", "font-size:153.85%;font-weight:500;"),
    ("settings", 1, "font-size:138%;font-weight:400;", "font-size:138%;font-weight:500;"),
    ("settings", 1, "font-size:22px;font-weight:400;", "font-size:22px;font-weight:500;"),
    ("settings", 1, "#title{font-weight:400}", "#title{font-weight:500}"),
    ("extensions", 1, "font-size:123%;font-weight:400;", "font-size:123%;font-weight:500;"),
    ("extensions", 1, "font-size:15px;font-weight:400;", "font-size:15px;font-weight:500;"),
    ("downloads", 1, "font-size:0.875rem;font-weight:400;", "font-size:0.875rem;font-weight:500;"),
    ("downloads", 1, "#name,#fileLink{font-weight:500;", "#name,#fileLink{font-weight:400;"),
    ("passwords", 2, ".page-title{font-weight:400}", ".page-title{font-weight:500}"),
    ("passwords", 2, "font-family:'Roboto';", "font-family:inherit;"),
    ("flags", 1, "font-size:1.4625rem;font-weight:400;", "font-size:1.4625rem;font-weight:500;"),
    # Colours that are written out.
    ("extensions", 2, "color:#6e6e6e;", "color:var(--cr-secondary-text-color);"),
    # On the flags page a list is clay only when it is not on Default. In the dark, white on that clay was too weak.
    ("flags", 1, "#flagsTemplate{background:rgba(255,255,255,.04)}", "#flagsTemplate{background:none}"),
    ("flag", 1, "select{background:white;border:1px solid var(--link-color);color:var(--link-color);",
     "select{background:var(--input-background);border:1px solid var(--blas-control-line);color:var(--primary-color);"),
    ("flag", 1, "select{background:var(--input-background);border:none;color:var(--primary-color)}",
     "select{background:var(--input-background);border:1px solid var(--blas-control-line);color:var(--primary-color)}"),
    ("flag", 1, "select{background:var(--link-color);color:white}", "select{background:var(--link-color);color:var(--blas-canvas)}"),
    # The words for an extension that Blas keeps for several profiles. SHOWN has the words the engine itself gives for it.
    ("extensions", 2, "Cra manages this extension. Remove it, or choose its profiles, in Cra’s Settings ▸ Extensions.",
     "Blas manages this extension. Remove it, or choose its profiles, in Blas’s Settings ▸ Extensions."),
]
# "Managed by Cra" comes from the engine's compiled code, and the script compares it to know such an extension. So the
# comparisons stay, and the name changes only where the page shows the words: the sign beside the switch, what a screen
# reader says for it, and the source of the extension.
RENAMED = '.replace("Managed by Cra","Managed by Blas")'
SHOWN = [
    ("extensions", 1, 'tooltip-text="${this.data.controlledInfo?.text||""}"', 'tooltip-text="${(this.data.controlledInfo?.text||"")' + RENAMED + '}"'),
    ("extensions", 1, 'icon-aria-label="${this.data.controlledInfo?.text||""}"', 'icon-aria-label="${(this.data.controlledInfo?.text||"")' + RENAMED + '}"'),
    ("extensions", 1, "if(this.data.locationText){return this.data.locationText}", "if(this.data.locationText){return this.data.locationText" + RENAMED + "}"),
    ("extensions", 1, "return this.data.locationText||getItemSourceString(", "return this.data.locationText?" + RENAMED + "||getItemSourceString("),
]
# Chrome's sign beside "About Blas", in each of the settings' four sets of signs: nothing but a name and one path.
SIGN = re.compile(r'<g id="chrome-product"(?: viewBox="[\d. -]+")?>\s*<path d="[-\d.,\sA-Za-z]+">\s*</path>\s*</g>')
SIGNS = {"settings": 4}


class Unknown(Exception):
    pass


def mark(sign):
    """The end of an edited script: which edits it has."""
    return f"\n/* Blas {hashlib.sha256(repr((EDITS, SHOWN, SIGNS, sign)).encode()).hexdigest()[:12]} */"


ANY_MARK = re.compile(r"\n/\* Blas [0-9a-f]{12} \*/ *\Z")


def edited(name, text, sign):
    """The script of page `name` with its edits, and `sign`, an SVG's box and path, for Chrome's. A script that has them
    already comes back as it is.

    V8 may have the engine's own script compiled in webui_code_cache, and it tells whether that still fits by little more
    than the script's length. So an edited script always ends with another length than it had."""
    if text.rstrip(" ").endswith(mark(sign)):
        return text
    if ANY_MARK.search(text):
        raise Unknown(f"the script of {name} has other edits; start from a fresh copy of the engine")

    def expect(found, times, what):
        if found != times:
            raise Unknown(f"the script of {name}: expected {times} times, found {found}: {what}")

    new = text
    for pages, times, theirs, ours in EDITS + SHOWN:
        if name in pages.split():
            expect(new.count(theirs), times, theirs)
            new = new.replace(theirs, ours)
    if name in SIGNS:
        box, path = sign
        new, found = SIGN.subn(f'<g id="chrome-product" viewBox="{box}"><path d="{path}"></path></g>', new)
        expect(found, SIGNS[name], "Chrome's sign")
    new += mark(sign)
    return new if len(new) != len(text) else new + " "
