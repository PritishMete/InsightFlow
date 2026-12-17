const assert = require('assert');
const fs = require('fs');
const vm = require('vm');
const path = require('path');

async function test() {
  const headers = ['product_name', 'brand_name', 'rating', 'rating_count',
    'marked_price', 'discounted_price', 'sizes', 'product_link'];
  const data = [headers, ...Array.from({length: 24324}, (_, i) =>
    ['Item ' + i, 'Brand', 4.2, i, 99, 49, 'S,M', i === 2 ? '' : 'x/' + (1000 + i % 100) + '/buy'])];
  const before = JSON.stringify(data);
  const output = data.map(() => [null]);
  const load = () => {};
  const range = {
    address: 'Source!C4:J24328', columnCount: 8, load,
    getRow(i) { assert.equal(i, 0); return {load, values: [headers]}; },
    getColumn(i) { assert.equal(i, 7); return {load, values: data.map(r => [r[i]])}; },
  };
  const source = {id: 'source-id', name: 'Source', load, getRange(address) {
    assert.equal(address, 'C4:J24328'); return range;
  }};
  let created = 0;
  const sheets = {
    load, items: [{name: 'Extracted_IDs'}],
    getActiveWorksheet: () => ({name: 'Quality_Report', load}),
    getItemOrNullObject: () => source,
    getItem(id) { assert.equal(id, source.id); return source; },
    add(name) {
      assert.equal(name, 'Extracted_IDs_2');
      created++;
      return {
        activate: load, getUsedRange: () => ({format: {autofitColumns: load}, select: load}),
        getRangeByIndexes(row, col, height, width) {
          return {
            format: {font: {}},
            copyFrom(src, type) {
              assert.strictEqual(src, range);
              assert.deepEqual([row, col, height, width], [0, 1, data.length, 8]);
              if (type === 'Values') data.forEach((r, i) => output[i].splice(1, 8, ...r));
            },
            set values(matrix) {
              assert.equal(col, 0);
              assert.equal(width, 1);
              matrix.forEach((r, i) => { output[row + i][0] = r[0]; });
            },
          };
        },
      };
    },
  };
  const workbook = {worksheets: sheets, settings: {
    getItemOrNullObject: () => ({load, value: JSON.stringify({
      name: source.name, id: source.id, rangeAddress: range.address,
    })}),
  }};
  const ctx = {window: {}, console, Excel: {run: fn => fn({workbook, sync: async () => {}})}};
  vm.createContext(ctx);
  for (const name of ['excel_helper', 'excel_secure_query', 'excel_secure_aggregation']) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, '../web', name + '.js'), 'utf8'), ctx);
  }
  const api = ctx.window;
  api.waitForOfficeReady = async () => {};
  api.insightflowRequireMutationAuthorization = async () => true;
  const query = 'Extract product ID from product_link as first column and keep all original columns';
  const {values, sourceRef} = JSON.parse(await api.getInsightFlowSourceData(query));
  assert(values.every(r => r.length === 1));
  const {operation} = JSON.parse(await api.executeSecureExcelQuery({query, rows: values}));
  const request = JSON.stringify({...operation, extractionSource: sourceRef,
    targetSheetName: 'Extracted_IDs', createOnly: true});
  const result = await api.jsWriteQueryResultToSheet(request);
  assert(result.success, result.error);
  assert.equal(result.processedRows, 24324);
  assert.equal(before, JSON.stringify(data));
  data.forEach((r, i) => assert.deepStrictEqual(output[i],
    [i === 0 ? 'product_id' : r[7].split('/')[1] || '', ...r]));
  data[1][7] = 'changed';
  assert.equal((await api.jsWriteQueryResultToSheet(request)).success, false);
  assert.equal(created, 1);
  // The key writer must validate current cells before it adds a sheet.
  range.rowCount = data.length;
  range.getColumn = i => ({load, values: data.map(row => [row[i]])});
  data[0][0] = 'Transaction ID';
  data[0][1] = 'Customer ID';
  data[0][2] = 'Record ID';
  data.slice(1).forEach((r,i) => {
    r[0] = 'T' + (i === 1 ? 0 : i);
    r[1] = 'C' + (i % 3);
    r[2] = String(i).padStart(6, '0');
  });
  const snapshot = JSON.stringify(data);
  const writeKey = keys => api.jsWriteQueryResultToSheet(JSON.stringify({
    keySheet: source.name, keyRowCount: data.length - 1, keyColumns: keys,
    targetSheetName: 'Extracted_IDs', createOnly: true,
  }));
  assert.equal((await writeKey(['Transaction ID'])).success, false);
  assert.equal(created, 1);
  const pair = await writeKey(['Transaction ID','Customer ID']);
  assert(pair.success, pair.error);
  data.forEach((r,i) => assert.deepStrictEqual(output[i],
    [i ? r[0] + '-' + r[1] : 'Composite Key', ...r]));
  const single = await writeKey(['Record ID']);
  assert(single.success, single.error);
  data.forEach((r,i) => assert.deepStrictEqual(output[i],
    [i ? r[2] : 'Primary Key', ...r]));
  assert.equal(snapshot, JSON.stringify(data));
  data[1][2] = '';
  assert.equal((await writeKey(['Record ID'])).success, false);
  assert.equal(created, 3);
  console.log('Full extraction passed, 24324 rows, 9 columns');
}
test().catch(e => {console.error(e); process.exitCode = 1;});
