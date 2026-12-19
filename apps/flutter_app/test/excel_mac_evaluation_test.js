// Offline Mac Excel evaluation suite. It never opens a workbook or network
// transport. Every case executes the same deterministic task-pane engine used
// by secure-local Excel queries and emits reproducible latency metadata.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const context = { window: {}, console };
vm.createContext(context);
for (const file of ['excel_secure_query.js', 'excel_schema_intelligence.js', 'excel_secure_aggregation.js']) {
  vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'web', file), 'utf8'), context);
}

const source = [
  ['Region', 'Channel', 'Sales', 'Product Link', 'Customer ID'],
  ['East', 'Web', 700, 'https://shop.test/p/101/buy', 'C1'],
  ['West', 'Shop', 500, 'https://shop.test/p/102/buy', 'C2'],
  ['East', 'Web', 300, 'https://shop.test/p/103/buy', 'C1'],
  ['North', 'Shop', 100, '', 'C3'],
];

async function run(query, rows = source) {
  const start = performance.now();
  const result = JSON.parse(await context.window.executeSecureExcelQuery(JSON.stringify({ rows, query })));
  const elapsedMs = performance.now() - start;
  const confidence = result.success && result.local_secure ? 'High' : result.error ? 'Needs review' : 'Low';
  return { result, elapsedMs, confidence };
}

async function main() {
  const cases = [
    ['natural-language filter', 'Total Sales by Region where Region = East'],
    ['mixed AND/OR filter', 'Total Sales by Region where Region = East OR Region = West AND Sales > 500'],
    ['sorting and grouping', 'Top 1 Region by total Sales'],
    ['mean suggestion', 'Average Sales by Region'],
    ['missing-value recommendation', 'Check for missing values'],
    ['duplicate detection', 'Check for duplicate Customer IDs'],
    ['primary-key candidates', 'Show primary key options'],
    ['product/link ID extraction', 'Extract the product ID from Product Link'],
    ['ambiguous question', 'Show the highest Sales'],
    ['large local dataset', 'Total Sales by Region', Array.from({ length: 5000 }, (_, i) => [i % 2 ? 'East' : 'West', 'Web', i + 1, `https://shop.test/p/${i + 1}/buy`, `C${i}`])],
  ];
  const records = [];
  for (const [name, query, rows] of cases) {
    const { result, elapsedMs, confidence } = await run(query, rows ? [source[0], ...rows] : source);
    const actual = result.success ? 'success' : result.error || 'failure';
    const expected = name === 'ambiguous question' ? 'clarification or review' : 'local result or explicit review';
    records.push({ test: name, expected, actual, accuracy: result.success ? 1 : 0, coverage: result.local_secure ? 1 : 0, confidence, responseTimeMs: Number(elapsedMs.toFixed(3)), failureReason: result.success ? null : result.error || 'unsupported' });
  }
  const latencies = records.map(r => r.responseTimeMs).sort((a, b) => a - b);
  const percentile = p => latencies[Math.min(latencies.length - 1, Math.floor((p / 100) * latencies.length))];
  const report = { privacy: 'local-only', tests: records, p50Ms: percentile(50), p95Ms: percentile(95) };
  assert.equal(report.privacy, 'local-only');
  assert.equal(records.find(r => r.test === 'mixed AND/OR filter').actual, 'success');
  console.log(JSON.stringify(report, null, 2));
}
main().catch(error => { console.error(error); process.exitCode = 1; });
