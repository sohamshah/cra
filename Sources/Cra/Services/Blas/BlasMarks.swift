import BlasKit
import Foundation

/// What the memory shows on a page itself: the text saved from it, and the place where reading stopped. Both are drawn as
/// highlights (CSS Custom Highlight API) from Cra's own world, so nothing is added to the page's document.
enum BlasMarks {
    /// Clay over the words, on a light page and on a dark one.
    static let fill = 0.24

    /// The page's text with the space between words left out, and where each part of it is. A selection has line ends and
    /// spaces that the document hasn't, so both are compared without any. Capitals may be the stylesheet's.
    private static let find = #"""
    const tight = s => { const t = s.replace(/[\s\u00a0\u00ad\u200b]+/g, ""), l = t.toLowerCase(); return l.length === t.length ? l : t };
    const read = () => {
      const nodes = [], starts = []; let flat = "", size = 0;
      const walk = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT, n => /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|TEXTAREA)$/.test(n.parentNode && n.parentNode.nodeName) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT);
      const parts = [];
      while (size < 2e6 && walk.nextNode()) { const t = tight(walk.currentNode.data); if (t) { nodes.push(walk.currentNode); starts.push(size); parts.push(t); size += t.length } }
      flat = parts.join("");
      const at = (i, end) => {
        let lo = 0, hi = starts.length - 1;
        while (lo < hi) { const m = (lo + hi + 1) >> 1; if (starts[m] <= i) lo = m; else hi = m - 1 }
        const d = nodes[lo].data; let left = i - starts[lo], o = 0;
        for (; o < d.length; o++) { if (/[\s\u00a0\u00ad\u200b]/.test(d[o])) continue; if (left-- === 0) break }
        return [nodes[lo], Math.min(d.length, end ? o + 1 : o)];
      };
      const range = (i, n) => { const r = new Range(), [a, b] = at(i, false), [c, d] = at(i + n - 1, true); r.setStart(a, b); r.setEnd(c, d); return r };
      const every = t => { const all = []; for (let i = flat.indexOf(t); i >= 0 && all.length < 200; i = flat.indexOf(t, i + 1)) all.push(i); return all };
      return { flat, range, every };
    };
    const paint = (name, css, ranges) => {
      if (!ranges.length) { CSS.highlights.delete(name); return }
      const key = "__" + name.replace("-", "_");
      if (!window[key]) { const s = window[key] = new CSSStyleSheet(); s.replaceSync(`::highlight(${name}){${css}}`); document.adoptedStyleSheets = [...document.adoptedStyleSheets, s] }
      CSS.highlights.set(name, new Highlight(...ranges));
    };
    """#
    private static let clay = "background-color:rgba(172,89,58,\(fill));text-decoration:underline 1.5px rgb(172,89,58)"

    /// Marks each text where it stands, by the words before it where it stands more than once. Of a text that has changed,
    /// the lines still there are marked. The answer is how many of them were found.
    static func show(_ notes: [NoteRecord]) -> String {
        let given = notes.map { ["id": String($0.id), "text": $0.text, "lead": $0.lead] }
        return #"""
        ((marks) => {
          if (!window.CSS || !CSS.highlights) return 0;
          \#(find)
          window.__blasMarks = [];
          if (!marks.length) { paint("blas-kept", "", []); return 0 }
          const page = read(), all = []; let found = 0;
          for (const m of marks) {
            const t = tight(m.text), lead = tight(m.lead), ranges = [];
            if (t.length < 2) continue;
            const near = i => { let n = 0; while (n < lead.length && i - n > 0 && page.flat[i - n - 1] === lead[lead.length - n - 1]) n++; return n };
            const places = page.every(t).sort((a, b) => near(b) - near(a) || a - b);
            if (places.length) ranges.push(page.range(places[0], t.length));
            else for (const line of m.text.split(/\n+/).map(tight).filter(l => l.length > 23)) { const i = page.flat.indexOf(line); if (i >= 0) ranges.push(page.range(i, line.length)) }
            if (ranges.length) { found++; all.push(...ranges); window.__blasMarks.push({ id: m.id, ranges }) }
          }
          paint("blas-kept", "\#(clay)", all);
          return found;
        })(\#(json(given)))
        """#
    }

    /// What is selected, the words before it, and the mark it is in: the caret alone in a mark, or the whole of it.
    static let selection = #"""
    (() => {
      const s = getSelection(); if (!s || !s.rangeCount) return null;
      const r = s.getRangeAt(0), text = String(s).trim().slice(0, 20000), tight = t => t.replace(/[\s\u00a0\u00ad\u200b]+/g, "").toLowerCase();
      // A selection may begin at the element around the text, so its ends say little: it has the mark's words and lies over it.
      const over = k => r.compareBoundaryPoints(Range.START_TO_END, k) > 0 && r.compareBoundaryPoints(Range.END_TO_START, k) < 0;
      const holds = m => text ? tight(m.ranges.join("")) === tight(text) && m.ranges.some(over) : m.ranges.some(k => k.comparePoint(r.startContainer, r.startOffset) === 0);
      let on = "";
      try { on = ((window.__blasMarks || []).find(holds) || { id: "" }).id } catch {}
      let lead = "", up = r.startContainer;
      try {
        for (let i = 0; i < 8 && up && tight(lead).length < 40; i++) { up = up.parentNode; if (!up || up.nodeType !== 1) break; const b = new Range(); b.setStart(up, 0); b.setEnd(r.startContainer, r.startOffset); lead = b.toString() }
      } catch {}
      return JSON.stringify({ text, lead: tight(lead).slice(-40), on });
    })()
    """#

    /// How far down the page has been seen, 0 to 1; and once a long page is being read, the words that stand a third of the
    /// way down the window, which is about where the eyes are.
    static let depth = #"""
    (() => {
      const e = document.scrollingElement; if (!e) return JSON.stringify({ depth: 0 });
      const depth = Math.min(1, (e.scrollTop + innerHeight) / Math.max(1, e.scrollHeight));
      if (e.scrollHeight < innerHeight * 3 || e.scrollTop < innerHeight * 0.6) return JSON.stringify({ depth });
      for (const [x, y] of [[0.5, 0.33], [0.4, 0.45], [0.5, 0.2], [0.35, 0.6]]) {
        let n = document.elementFromPoint(innerWidth * x, innerHeight * y);
        for (let i = 0; i < 4 && n && n !== document.body; i++, n = n.parentElement) {
          const t = (n.innerText || "").trim();
          if (t.length > 2000) break;
          if (t.length >= 40 && !n.closest("nav,header,footer,aside,[contenteditable]")) return JSON.stringify({ depth, words: t.replace(/\s+/g, " ").slice(0, 160) });
        }
      }
      return JSON.stringify({ depth });
    })()
    """#

    /// Whether the page still stands at its top, and is long. It is asked before the offer to go on.
    static let isAtTop = "(() => { const e = document.scrollingElement; return !!e && e.scrollTop < innerHeight * 0.5 && e.scrollHeight > innerHeight * 2 })()"

    /// Brings the words back to where the eyes were, and marks them for a moment. Words no longer there: as far down as before.
    static func goOn(at words: String, depth: Double, moves: Bool) -> String {
        #"""
        ((words, depth, smooth) => {
          \#(find)
          const page = read(), t = tight(words); let i = -1;
          for (const n of [t.length, 60, 30]) { if (n <= t.length && (i = page.flat.indexOf(t.slice(0, n))) >= 0) break }
          const behavior = smooth ? "smooth" : "instant";
          if (i < 0) { scrollTo({ top: Math.max(0, depth * document.scrollingElement.scrollHeight - innerHeight), behavior }); return false }
          const r = page.range(i, Math.min(t.length, page.flat.length - i));
          scrollTo({ top: Math.max(0, r.getBoundingClientRect().top + scrollY - innerHeight * 0.33), behavior });
          if (window.CSS && CSS.highlights) { paint("blas-place", "background-color:rgba(172,89,58,\#(fill))", [r]); setTimeout(() => CSS.highlights.delete("blas-place"), 3200) }
          return true;
        })(\#(json([words])).at(0), \#(depth), \#(moves))
        """#
    }

    private static func json(_ value: Any) -> String { (try? JSONSerialization.data(withJSONObject: value)).map { String(decoding: $0, as: UTF8.self) } ?? "[]" }

    /// What `depth` and `selection` answer.
    static func object(_ value: Any?) -> [String: Any] { (value as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? [:] }
}
