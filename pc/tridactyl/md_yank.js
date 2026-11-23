// md_yank.js -- hint the text-bearing elements on the page (exactly like
// `:hint -p`), then copy the one you pick as Markdown, with links turned
// into [text](url).
//
// Wired up in tridactylrc:  bind yp js -r md_yank.js

(async () => {
    // ------------------------------- helpers -------------------------------
    const BLOCK = new Set([
        "ADDRESS", "ARTICLE", "ASIDE", "DD", "DIV", "DL", "DT", "FIELDSET",
        "FIGCAPTION", "FIGURE", "FOOTER", "FORM", "HEADER", "MAIN", "NAV",
        "P", "SECTION", "TABLE", "UL", "OL",
    ]);
    const SKIP = new Set([
        "SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE", "BUTTON", "INPUT", "SELECT",
        "TEXTAREA", "SVG", "CANVAS", "VIDEO", "AUDIO", "IFRAME", "LINK", "META",
    ]);

    // Squash runs of whitespace (including NBSPs and zero-width junk).
    const collapse = s =>
        s.replace(/[\u200b-\u200d\ufeff]/g, "").replace(/[ \t\r\n\f\v\u00a0]+/g, " ");

    // Only the characters that would actually start Markdown markup.
    const escapeText = s => s.replace(/([\\`*[\]])/g, "\\$1");

    const absolute = href => {
        try {
            const u = new URL(href, document.baseURI);
            return /^(https?|mailto|ftp|file):$/.test(u.protocol) ? u.href : null;
        } catch (e) {
            return null;
        }
    };

    // Wrap content in markers without swallowing the spaces around it.
    const decorate = (inner, format) => {
        const m = /^(\s*)([\s\S]*?)(\s*)$/.exec(inner);
        if (!m || m[2] === "") return inner;
        return m[1] + format(m[2]) + m[3];
    };

    const codeSpan = s => {
        const runs = s.match(/`+/g) || [""];
        const n = Math.max(1, ...runs.map(r => r.length + 1));
        const pad = /^`|`$|^\s|\s$/.test(s) ? " " : "";
        return "`".repeat(n) + pad + s + pad + "`".repeat(n);
    };

    const fenceFor = s => {
        const runs = s.match(/`+/g) || [""];
        return "`".repeat(Math.max(3, ...runs.map(r => r.length + 1)));
    };

    // ------------------------------ renderer ------------------------------
    const children = (node, ctx) =>
        Array.prototype.map.call(node.childNodes, c => render(c, ctx)).join("");

    function renderTable(table, ctx) {
        const rows = Array.prototype.slice.call(table.rows || []);
        if (rows.length === 0) return children(table, ctx);
        const line = row =>
            "| " +
            Array.prototype.map
                .call(row.cells, c => collapse(children(c, ctx)).trim().replace(/\|/g, "\\|"))
                .join(" | ") +
            " |";
        const out = rows.map(line);
        if (out.length > 1) {
            out.splice(1, 0, "| " + Array.prototype.map.call(rows[0].cells, () => "---").join(" | ") + " |");
        }
        return "\n\n" + out.join("\n") + "\n\n";
    }

    function renderItem(item, ctx) {
        const depth = ctx.depth || 0;
        const parent = item.parentElement;
        let marker = "- ";
        if (parent && parent.tagName === "OL") {
            const items = Array.prototype.filter.call(parent.children, c => c.tagName === "LI");
            const start = parseInt(parent.getAttribute("start") || "1", 10) || 1;
            marker = start + items.indexOf(item) + ". ";
        }
        let own = "";
        let nested = "";
        Array.prototype.forEach.call(item.childNodes, c => {
            if (c.nodeType === 1 && (c.tagName === "UL" || c.tagName === "OL")) {
                nested += render(c, { depth: depth + 1 });
            } else {
                own += render(c, { depth: depth + 1 });
            }
        });
        own = own.trim().replace(/\n{2,}/g, "\n");
        const indent = "  ".repeat(depth);
        if (own) own = own.split("\n").map(l => l.trim()).join("\n" + indent + "  ");
        return "\n" + indent + (own ? marker + own : marker.trimEnd()) + nested.replace(/\n+$/, "");
    }

    function render(node, ctx) {
        if (node.nodeType === 3) return escapeText(collapse(node.nodeValue));
        if (node.nodeType !== 1) return "";

        const tag = node.tagName;
        if (SKIP.has(tag)) return "";
        // Drop visually hidden text (e.g. Wikipedia's hidden annotations).
        const style = (node.getAttribute("style") || "").replace(/\s+/g, "").toLowerCase();
        if (node.hidden || style.includes("display:none") || style.includes("visibility:hidden")) return "";

        switch (tag) {
            case "BR":
                return "\n";
            case "HR":
                return "\n\n---\n\n";
            case "IMG": {
                const src = absolute(node.getAttribute("src"));
                const alt = collapse(node.getAttribute("alt") || "");
                return src ? `![${escapeText(alt)}](${src})` : "";
            }
            case "CODE":
                return codeSpan(node.textContent);
            case "PRE": {
                const text = node.textContent.replace(/^\n+|\n+$/g, "");
                if (!text.trim()) return "";
                const f = fenceFor(text);
                return "\n\n" + f + "\n" + text + "\n" + f + "\n\n";
            }
            case "A": {
                const href = absolute(node.getAttribute("href"));
                const body = children(node, ctx);
                if (!href) return body;
                if (!body.trim()) return `<${href}>`;
                return decorate(body, t => `[${t}](${href})`);
            }
            case "STRONG":
            case "B":
                return decorate(children(node, ctx), t => `**${t}**`);
            case "EM":
            case "I":
                return decorate(children(node, ctx), t => `*${t}*`);
            case "DEL":
            case "S":
            case "STRIKE":
                return decorate(children(node, ctx), t => `~~${t}~~`);
            case "H1":
            case "H2":
            case "H3":
            case "H4":
            case "H5":
            case "H6":
                return "\n\n" + "#".repeat(Number(tag[1])) + " " +
                    collapse(children(node, ctx)).trim() + "\n\n";
            case "BLOCKQUOTE": {
                const inner = children(node, ctx).trim();
                if (!inner) return "";
                const quoted = inner.split("\n").map(l => (l ? "> " + l : ">")).join("\n");
                return "\n\n" + quoted + "\n\n";
            }
            case "TABLE":
                return renderTable(node, ctx);
            case "LI":
                return renderItem(node, ctx);
        }

        if (BLOCK.has(tag)) return "\n\n" + children(node, ctx) + "\n\n";
        return children(node, ctx);
    }

    // ------------------------------- main ----------------------------------
    const toMarkdown = el =>
        render(el, { depth: 0 })
            .replace(/[ \t]+\n/g, "\n")
            .replace(/\n{3,}/g, "\n\n")
            .trim();

    let md = "";
    try {
        // The same hintables as `:hint -p`: every visible element with its own
        // text, so whole sections and their individual items are all pickable.
        const el = await tri.hinting_content.hintElements(tri.dom.elementsWithText());
        if (el) md = toMarkdown(el.cloneNode(true));
    } catch (e) {
        tri.excmds.fillcmdline_tmp(3000, "md_yank: hint failed: " + e);
        return;
    }

    if (!md) {
        tri.excmds.fillcmdline_tmp(3000, "md_yank: nothing to copy.");
        return;
    }

    await tri.excmds.clipboard("yank", md);
    const preview = md.replace(/\s+/g, " ").slice(0, 60);
    tri.excmds.fillcmdline_tmp(2500, "MD: " + preview + (md.length > 60 ? "…" : ""));
})();
