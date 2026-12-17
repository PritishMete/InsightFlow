// Dedicated task-pane worker. No network, storage, workbook or DOM APIs.
'use strict';
const invisible = /[\u00A0\u200B\u200C\u200D\uFEFF\u00AD\u2060]/g;
function clean(value) {
    if (value == null) return '';
    if (typeof value === 'boolean') return value ? 'TRUE' : 'FALSE';
    return typeof value === 'string' ? value.replace(invisible, '').trim() : String(value);
}

// Retain at most one scan in memory. Recompute counts only for columns whose
// values changed. Row insertions and deletions invalidate all counts.
let previous = null;
function profile(snapshot) {
    const matrix = JSON.parse(snapshot);
    const rows = matrix.filter(row => row.some(v => v != null && String(v).trim()));
    const headers = rows[0].map(v => String(v ?? '').trim());
    if (new Set(headers).size !== headers.length) return null;
    const result = {missing_values: Object.create(null), unique_values: Object.create(null),
        duplicate_values: Object.create(null)};
    const reuse = previous && previous.rows.length === rows.length;
    for (let j = 0; j < headers.length; j++) {
        const h = headers[j];
        if (reuse && previous.headers[j] === h &&
            rows.every((r, i) => r[j] === previous.rows[i][j])) {
            for (const k of Object.keys(result)) result[k][h] = previous.result[k][h];
            continue;
        }
        const seen = new Set();
        let missing = 0;
        for (let i = 1; i < rows.length; i++) {
            const v = clean(rows[i][j]);
            if (v === '') missing++;
            else seen.add(v);
        }
        result.missing_values[h] = missing;
        result.unique_values[h] = seen.size;
        result.duplicate_values[h] = rows.length - 1 - missing - seen.size;
    }
    previous = {rows, headers, result};
    return result;
}
self.onmessage = ({data}) => {
    try { self.postMessage(JSON.stringify(profile(data))); }
    catch (_) { previous = null; self.postMessage(null); }
};
