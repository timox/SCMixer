// Garde du contournement QV4-CLONEBLOCK (docs/defaut-qt-v4-cloneblock.md) : échoue si une boucle
// « for (let|const x = …; …; …) » dont la variable x est reprise par une fermeture apparaît dans le
// code exécuté par QV4 (qml/, tests/qml/) sans le marqueur du contournement juste au-dessus.
// À retirer avec les marqueurs quand tst_qv4_cloneblock passera (Qt corrigé).
import fs from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';

const desktop = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MARK = 'Contournement défaut Qt 6.12 QV4-CLONEBLOCK';

function tokenize(src) {
    const toks = [];
    let i = 0, line = 1;
    const push = (type, value, l) => toks.push({type, value, line: l});
    const regexAllowed = () => {
        const t = toks[toks.length - 1];
        if (!t) return true;
        if (t.type === 'punct') return !/^[)\]}]$/.test(t.value);
        if (t.type === 'word') return /^(return|typeof|case|in|of|new|delete|void|throw|else|do)$/.test(t.value);
        return false;
    };
    while (i < src.length) {
        const c = src[i];
        if (c === '\n') { line++; i++; continue; }
        if (/\s/.test(c)) { i++; continue; }
        if (src.startsWith('//', i)) { const e = src.indexOf('\n', i); push('comment', src.slice(i, e < 0 ? src.length : e), line); i = e < 0 ? src.length : e; continue; }
        if (src.startsWith('/*', i)) { const e = src.indexOf('*/', i + 2); const s = src.slice(i, e + 2); line += (s.match(/\n/g) || []).length; i = e + 2; continue; }
        if (c === '"' || c === "'" || c === '`') {
            const l0 = line; let j = i + 1;
            while (j < src.length && src[j] !== c) { if (src[j] === '\\') j++; if (src[j] === '\n') line++; j++; }
            push('string', src.slice(i, j + 1), l0); i = j + 1; continue;
        }
        if (c === '/' && regexAllowed()) {
            let j = i + 1, cls = false;
            while (j < src.length && src[j] !== '\n') {
                if (src[j] === '\\') { j += 2; continue; }
                if (src[j] === '[') cls = true; else if (src[j] === ']') cls = false;
                else if (src[j] === '/' && !cls) break;
                j++;
            }
            if (src[j] === '/') { j++; while (/[a-z]/.test(src[j] || '')) j++; push('regex', src.slice(i, j), line); i = j; continue; }
        }
        const w = /^[A-Za-z_$][\w$]*/.exec(src.slice(i, i + 200));
        if (w) { push('word', w[0], line); i += w[0].length; continue; }
        const n = /^\d[\w.]*/.exec(src.slice(i, i + 50));
        if (n) { push('num', n[0], line); i += n[0].length; continue; }
        if (src.startsWith('=>', i)) { push('punct', '=>', line); i += 2; continue; }
        if (src.startsWith('...', i)) { push('punct', '...', line); i += 3; continue; }
        push('punct', c, line); i++;
    }
    return toks;
}

const open = {'(': ')', '[': ']', '{': '}'};
function matchClose(t, k) {
    let depth = 0;
    for (let j = k; j < t.length; j++) {
        if (t[j].type !== 'punct') continue;
        if (open[t[j].value]) depth++;
        else if (/^[)\]}]$/.test(t[j].value)) { depth--; if (depth === 0) return j; }
    }
    return t.length - 1;
}
// Fin d'une instruction sans accolades : jusqu'au « ; » ou à la fin de ligne au niveau 0.
function statementEnd(t, k) {
    let depth = 0;
    for (let j = k; j < t.length; j++) {
        const v = t[j].value;
        if (t[j].type === 'punct' && open[v]) depth++;
        else if (t[j].type === 'punct' && /^[)\]}]$/.test(v)) { if (depth === 0) return j - 1; depth--; }
        else if (depth === 0 && v === ';') return j;
        if (depth === 0 && j + 1 < t.length && t[j + 1].line !== t[j].line && !/^[.?:+\-*/&|,(]$/.test(t[j + 1].value)
            && !/^[.?:+\-*/&|,(=]$/.test(v) && !(t[j].type === 'word' && v === 'else') && !(t[j + 1].value === 'else')) {
            if (t[k].value === 'for' || t[k].value === 'if' || t[k].value === 'while') continue;
            return j;
        }
    }
    return t.length - 1;
}
// Étendue d'une fermeture à partir de « => » (index a) ou de « function » (index f).
function closureRange(t, k) {
    if (t[k].value === 'function') {
        let j = k + 1; if (t[j].type === 'word') j++;
        const pClose = matchClose(t, j); const bOpen = pClose + 1;
        return {params: t.slice(j + 1, pClose).filter(x => x.type === 'word').map(x => x.value), start: bOpen, end: matchClose(t, bOpen)};
    }
    // paramètres de la flèche
    let params = [], pEnd = k - 1;
    if (t[pEnd].value === ')') { let d = 0, j = pEnd; for (; j >= 0; j--) { if (t[j].value === ')') d++; else if (t[j].value === '(') { d--; if (d === 0) break; } } params = t.slice(j + 1, pEnd).filter(x => x.type === 'word').map(x => x.value); }
    else if (t[pEnd].type === 'word') params = [t[pEnd].value];
    const s = k + 1;
    if (t[s].value === '{') return {params, start: s, end: matchClose(t, s)};
    let depth = 0;
    for (let j = s; j < t.length; j++) {
        const v = t[j].value;
        if (t[j].type === 'punct' && open[v]) depth++;
        else if (t[j].type === 'punct' && /^[)\]}]$/.test(v)) { if (depth === 0) return {params, start: s, end: j - 1}; depth--; }
        else if (depth === 0 && (v === ',' || v === ';')) return {params, start: s, end: j - 1};
    }
    return {params, start: s, end: t.length - 1};
}
function usesName(t, a, b, name) {
    for (let j = a; j <= b; j++)
        if (t[j].type === 'word' && t[j].value === name && t[j - 1]?.value !== '.' && !(t[j + 1]?.value === ':' && /^[{,]$/.test(t[j - 1]?.value)))
            return t[j].line;
    return 0;
}

// Boucles classiques (seule forme qui clone le contexte de bloc à chaque itération) avec capture.
export function scanSource(src) {
    const t = tokenize(src);
    const hits = [];
    for (let k = 0; k < t.length; k++) {
        if (!(t[k].type === 'word' && t[k].value === 'for' && t[k + 1]?.value === '(')) continue;
        if (!/^(let|const)$/.test(t[k + 2]?.value || '')) continue;
        const pClose = matchClose(t, k + 1);
        const head = t.slice(k + 3, pClose);
        const ofIn = head.findIndex(x => x.type === 'word' && (x.value === 'of' || x.value === 'in'));
        if (ofIn > 0 && !head.slice(0, ofIn).some(y => y.value === ';' || y.value === '=')) continue;
        const names = [];
        let d = 0, expectName = true;
        for (let j = k + 3; j < pClose; j++) {
            const v = t[j].value;
            if (v === ';' && d === 0) break;
            if (t[j].type === 'punct' && open[v]) d++; else if (t[j].type === 'punct' && /^[)\]}]$/.test(v)) d--;
            if (d === 0 && v === ',') expectName = true;
            else if (expectName && t[j].type === 'word') { names.push(v); expectName = false; }
            else if (d === 0 && v === '=') expectName = false;
        }
        const bStart = pClose + 1;
        const bEnd = t[bStart]?.value === '{' ? matchClose(t, bStart) : statementEnd(t, bStart);
        const ranges = [];
        for (let j = k + 3; j <= bEnd; j++)
            if ((t[j].type === 'punct' && t[j].value === '=>') || (t[j].type === 'word' && t[j].value === 'function')) ranges.push(closureRange(t, j));
        const captured = names.find(name => ranges.some(r => !r.params.includes(name) && usesName(t, r.start, r.end, name)));
        if (!captured) continue;
        const marked = t.slice(Math.max(0, k - 3), k).some(x => x.type === 'comment' && x.value.includes(MARK));
        hits.push({line: t[k].line, name: captured, marked});
    }
    return hits;
}

function sources(dir) {
    const out = [];
    for (const e of fs.readdirSync(dir, {withFileTypes: true})) {
        const p = path.join(dir, e.name);
        if (e.isDirectory()) out.push(...sources(p));
        else if (/\.(qml|js)$/.test(e.name)) out.push(p);
    }
    return out;
}

test('le scanner reconnaît le motif du cas minimal', () => {
    const hits = scanSource(fs.readFileSync(path.join(desktop, 'tests/qt-defaut/clone-block.js'), 'utf8'));
    assert.deepEqual(hits.map(h => h.name), ['n']);
});

test('le scanner ignore une constante du corps et les boucles for…of', () => {
    assert.equal(scanSource('for (let i = 0; i < 3; ++i) { const v = i; a.some(x => x === v) }').length, 0);
    assert.equal(scanSource('for (const v of list) a.some(x => x === v)').length, 0);
    assert.equal(scanSource('for (let i = 0; i < 3; ++i) a.some(i => i > 0)').length, 0);
    assert.equal(scanSource('for (let i = 0; i < 3; ++i) a.some(x => x === i)').length, 1);
});

test('aucune boucle QV4-CLONEBLOCK sans marqueur dans qml/ et tests/qml/', () => {
    const offenders = [];
    for (const dir of ['qml', 'tests/qml'])
        for (const file of sources(path.join(desktop, dir)))
            for (const hit of scanSource(fs.readFileSync(file, 'utf8')))
                if (!hit.marked) offenders.push(`${path.relative(desktop, file)}:${hit.line} (${hit.name})`);
    assert.deepEqual(offenders, []);
});
