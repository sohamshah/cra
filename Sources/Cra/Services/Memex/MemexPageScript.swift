import Foundation
import MemexKit

/// Reads the page in Cra's own isolated world: its words as a reader sees them, what it says of itself, and its links.
enum MemexPageScript {
    static let reading = #"""
    (() => {
      // The PDF viewer keeps its words to itself.
      if (document.contentType === "application/pdf" || document.querySelector('body > embed[type="application/pdf"]')) return JSON.stringify({ pdf: true, url: location.href });
      const meta = (...names) => {
        for (const n of names) {
          const e = document.querySelector(`meta[property="${n}"],meta[name="${n}"],meta[itemprop="${n}"]`);
          const v = e && e.content && e.content.trim();
          if (v) return v;
        }
        return "";
      };
      const shown = e => { try { return e.checkVisibility ? e.checkVisibility({ visibilityProperty: true }) : !!e.getClientRects().length } catch { return true } };
      const secret = [...document.querySelectorAll('input[type="password"],input[autocomplete="cc-number"],input[autocomplete="one-time-code"]')].some(shown);
      if (secret) return JSON.stringify({ secret: true });
      const ld = [];
      for (const s of [...document.querySelectorAll('script[type="application/ld+json"]')].slice(0, 6)) {
        try { const j = JSON.parse(s.textContent); (Array.isArray(j) ? j : j["@graph"] || [j]).forEach(x => x && typeof x === "object" && ld.push(x)) } catch {}
      }
      const names = a => (Array.isArray(a) ? a : [a]).map(x => typeof x === "string" ? x : x && x.name).filter(x => typeof x === "string" && !/^https?:/.test(x)).join(", ");
      const about = ld.find(x => x.author);
      const dated = ld.find(x => x.datePublished);
      const papers = [...document.querySelectorAll('meta[name="citation_author"]')].map(e => e.content.split(",").reverse().join(" ").trim()).slice(0, 8).join(", ");

      const skip = new Set(["SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE", "SVG", "CANVAS", "IFRAME", "INPUT", "TEXTAREA", "SELECT", "BUTTON", "NAV", "FOOTER", "VIDEO", "AUDIO", "OBJECT"]);
      const roles = new Set(["navigation", "banner", "contentinfo", "search", "menu", "menubar", "toolbar", "dialog", "alertdialog", "tooltip"]);
      const block = /^(P|DIV|SECTION|ARTICLE|LI|UL|OL|H[1-6]|BLOCKQUOTE|PRE|TR|TABLE|DL|DT|DD|FIGURE|FIGCAPTION|MAIN|HEADER|ASIDE|DETAILS|SUMMARY|BR|HR)$/;
      const most = 400000, started = performance.now();
      const read = root => {
        const out = []; let size = 0;
        const add = t => { out.push(t); size += t.length };
        const walk = n => {
          if (size > most || performance.now() - started > 250) return;
          if (n.nodeType === 3) { const t = n.data.replace(/[\s\u00a0]+/g, " "); if (t !== " " || (out.length && !/\s$/.test(out[out.length - 1]))) add(t); return }
          if (n.nodeType !== 1 && n.nodeType !== 11) return;
          if (n.nodeType === 1) {
            if (skip.has(n.tagName.toUpperCase()) || roles.has(n.getAttribute("role")) || n.getAttribute("aria-hidden") === "true" || n.hidden) return;
            // A draft being written isn't what the page says.
            if (n.isContentEditable && n.getAttribute("role") === "textbox" && n.closest("form")) return;
            if (!shown(n) && getComputedStyle(n).display !== "contents") return;
          }
          const apart = n.nodeType === 1 && block.test(n.tagName);
          if (apart) add("\n");
          for (const c of (n.shadowRoot || n).childNodes) walk(c);
          if (apart) add("\n");
        };
        walk(root);
        return out.join("").replace(/[ \t]*\n[ \t\n]*/g, "\n").trim();
      };
      const whole = document.body;
      if (!whole) return JSON.stringify({ empty: true });
      let root = [...document.querySelectorAll('main,[role="main"],article')].filter(shown).sort((a, b) => b.textContent.length - a.textContent.length)[0];
      let text = root ? read(root) : "";
      if (text.length < 400) { const all = read(whole); if (all.length > text.length * 2) { text = all; root = whole } }
      const links = [], seen = new Set();
      for (const a of (root || whole).querySelectorAll("a[href]")) {
        if (links.length >= 250) break;
        const h = a.href;
        if (!/^https?:/.test(h) || seen.has(h) || h.split("#")[0] === location.href.split("#")[0]) continue;
        seen.add(h); links.push([h, (a.textContent || "").replace(/\s+/g, " ").trim().slice(0, 160)]);
      }
      return JSON.stringify({
        url: location.href, title: document.title, about: meta("description", "og:description", "twitter:description").slice(0, 1200),
        author: papers || meta("author", "article:author", "parsely-author").replace(/^https?:.*/, "") || names(about && about.author) || "",
        site: meta("og:site_name", "application-name"), image: meta("og:image", "twitter:image"), language: document.documentElement.lang || "",
        published: meta("article:published_time", "datePublished", "citation_publication_date", "date") || (dated && dated.datePublished) || "",
        tags: [...document.querySelectorAll('meta[property="article:tag"]')].map(e => e.content).concat(meta("keywords", "news_keywords").split(",")).map(x => x.trim()).filter(Boolean).slice(0, 12),
        text, links
      });
    })()
    """#

    /// How far down the page has been seen, 0 to 1.
    static let depth = "(() => { const e = document.scrollingElement; return e ? Math.min(1, (e.scrollTop + innerHeight) / Math.max(1, e.scrollHeight)) : 0 })()"

    static let selection = "(() => { const s = String(getSelection() || '').trim(); return s.slice(0, 20000) })()"

    static func parameters(_ expression: String) -> String {
        (try? JSONSerialization.data(withJSONObject: ["expression": expression, "returnByValue": true])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// The value a Runtime.evaluate answer holds.
    static func value(_ answer: String?) -> Any? {
        let object = answer.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        return (object?["result"] as? [String: Any])?["value"]
    }

    enum Reading: Sendable { case page(url: String, PageReading), pdf(url: String), secret, nothing }

    static func reading(_ value: Any?) -> Reading {
        guard let text = value as? String, let made = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return .nothing }
        if made["secret"] as? Bool == true { return .secret }
        guard let url = made["url"] as? String else { return .nothing }
        if made["pdf"] as? Bool == true { return .pdf(url: url) }
        func string(_ key: String) -> String { made[key] as? String ?? "" }
        let links = (made["links"] as? [[String]] ?? []).compactMap { $0.count == 2 ? PageReading.Link(address: $0[0], anchor: $0[1]) : nil }
        return .page(url: url, PageReading(title: string("title"), about: string("about"), author: string("author"), siteName: string("site"), image: string("image"),
                                           language: string("language"), published: MemexDates.parse(string("published").replacingOccurrences(of: "/", with: "-")),
                                           tags: made["tags"] as? [String] ?? [], text: string("text"), links: links))
    }
}
