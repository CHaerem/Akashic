#!/usr/bin/env node
// DIFF-18 — static redirect pages for the QR codes printed in a physical photo book.
//
// A printed book lives for decades, so the URL on the paper must never depend on how the app
// happens to route today. Each code points at a path WE own — https://akashic.no/bok/<book>/<page>
// — and this script writes one tiny static page per path that forwards to the live deep link
// (`/?journey=<slug>&day=<n>`). If the app's routes change, only the target in links.json moves;
// the paper keeps working.
//
// Why static files and not SPA routing: GitHub Pages serves a directory's index.html with no
// configuration, the page works with JavaScript off (meta refresh) and the AASA claims only "/"
// with a `journey` query, so these paths open in the browser on every phone, app or no app.
// The service worker is told to leave /bok/ alone (vite.config.js navigateFallbackDenylist) —
// otherwise a returning visitor would get the cached SPA shell with no query and land on the
// globe instead of the day.

import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..', '..');

const escapeHtml = (s) =>
    String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

/** The deep link a printed path forwards to. `day` null = the whole journey. */
export function targetFor(journey, day) {
    const q = new URLSearchParams({ journey });
    if (day !== null && day !== undefined) q.set('day', String(day));
    return `/?${q.toString()}`;
}

export function redirectPage(target, title) {
    const t = escapeHtml(target);
    return `<!doctype html>
<html lang="nb">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="robots" content="noindex" />
<meta http-equiv="refresh" content="0; url=${t}" />
<title>${escapeHtml(title)} — Akashic</title>
<script>location.replace(${JSON.stringify(target)});</script>
</head>
<body style="background:#0a0a0f;color:#ddd;font-family:-apple-system,sans-serif;padding:2rem">
<p>Åpner <a href="${t}" style="color:#9cf">${escapeHtml(title)}</a> …</p>
</body>
</html>
`;
}

/** Every file the link map implies, as { relative path → contents }. Pure, so the test can diff it. */
export function pagesFor(map) {
    const out = {};
    for (const [book, spec] of Object.entries(map.books)) {
        if (!/^[a-z0-9-]+$/.test(book)) throw new Error(`book key must be a url slug: ${book}`);
        out[`bok/${book}/index.html`] = redirectPage(targetFor(spec.journey, null), spec.title);
        for (const [page, day] of Object.entries(spec.pages)) {
            if (!/^[0-9]+$/.test(page)) throw new Error(`page key must be digits: ${book}/${page}`);
            out[`bok/${book}/${page}/index.html`] = redirectPage(targetFor(spec.journey, day), `${spec.title}, dag ${page}`);
        }
    }
    return out;
}

export function loadMap() {
    return JSON.parse(readFileSync(join(here, 'links.json'), 'utf8'));
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
    const pub = join(root, 'public');
    rmSync(join(pub, 'bok'), { recursive: true, force: true });
    const pages = pagesFor(loadMap());
    for (const [rel, html] of Object.entries(pages)) {
        mkdirSync(dirname(join(pub, rel)), { recursive: true });
        writeFileSync(join(pub, rel), html);
    }
    console.log(`wrote ${Object.keys(pages).length} pages under public/bok/`);
}
