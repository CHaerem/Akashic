// DIFF-18 — the printed-book links are a promise on paper, so the committed pages under
// public/bok/ must be exactly what links.json says, and every printed key must keep resolving.
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { loadMap, pagesFor, targetFor } from './generate.mjs';

const pub = join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'public');

function filesUnder(dir) {
    return readdirSync(dir).flatMap((name) => {
        const p = join(dir, name);
        return statSync(p).isDirectory() ? filesUnder(p) : [relative(pub, p)];
    });
}

describe('printed-book links (DIFF-18)', () => {
    const map = loadMap();
    const expected = pagesFor(map);

    it('the committed public/bok/ matches links.json exactly — run scripts/book/generate.mjs', () => {
        expect(filesUnder(join(pub, 'bok')).sort()).toEqual(Object.keys(expected).sort());
        for (const [rel, html] of Object.entries(expected)) {
            expect(readFileSync(join(pub, rel), 'utf8'), rel).toBe(html);
        }
    });

    it('the Kenya book links forward to the mount-kenya journey, page N to day N', () => {
        expect(expected['bok/kenya/index.html']).toContain('location.replace("/?journey=mount-kenya")');
        expect(expected['bok/kenya/3/index.html']).toContain('location.replace("/?journey=mount-kenya&day=3")');
    });

    it('works without JavaScript too (meta refresh, ampersand escaped)', () => {
        expect(expected['bok/kenya/3/index.html']).toContain(
            '<meta http-equiv="refresh" content="0; url=/?journey=mount-kenya&amp;day=3" />');
    });

    it('builds the same query the web app parses (useTrekData parseUrlParams)', () => {
        const q = new URLSearchParams(targetFor('mount-kenya', 4).slice(2));
        expect(q.get('journey')).toBe('mount-kenya');
        expect(Number.parseInt(q.get('day'), 10)).toBe(4);
        expect(targetFor('mount-kenya', null)).toBe('/?journey=mount-kenya');
    });

    it('refuses keys that would not be a safe printed path', () => {
        expect(() => pagesFor({ books: { 'Ken ya': { journey: 'x', title: 't', pages: {} } } })).toThrow();
        expect(() => pagesFor({ books: { kenya: { journey: 'x', title: 't', pages: { 'a': 1 } } } })).toThrow();
    });
});
