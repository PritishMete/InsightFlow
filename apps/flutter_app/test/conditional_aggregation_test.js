const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const context = { window: {}, console };
vm.createContext(context);
const base = fs.readFileSync(path.join(__dirname, '..', 'web', 'excel_secure_query.js'), 'utf8');
const schema = fs.readFileSync(path.join(__dirname, '..', 'web', 'excel_schema_intelligence.js'), 'utf8');
const aggregation = fs.readFileSync(path.join(__dirname, '..', 'web', 'excel_secure_aggregation.js'), 'utf8');
vm.runInContext(base, context);
vm.runInContext(schema, context);
vm.runInContext(aggregation, context);

async function execute(rows, query) {
  return JSON.parse(await context.window.executeSecureExcelQuery(JSON.stringify({ rows, query })));
}
function clone(rows) { return JSON.parse(JSON.stringify(rows)); }

async function run() {
  const sales = [['Area','Channel','Amount','Status'], ['A','Web',8,'Paid'],
    ['A','Shop',12,'Paid'], ['B','Web',50,'Returned'], ['B','Web',5,'Paid']];
  const ranked = await execute(sales, 'Top 1 Area by total Amount for Paid Web orders only');
  assert.deepStrictEqual(ranked.operation.rows, [{Area:'A', 'Total Amount':8}]);
  const avg = await execute(sales, 'Average Amount by Area for Paid orders only');
  assert.strictEqual(avg.operation.rows[0]['Average Amount'], 10);
  assert.strictEqual((await execute(sales, 'Total Amount by Area for Unknown orders only')).success, false);
  assert.strictEqual((await execute(sales, 'Total Amount by Area where Amount > 10')).operation.rows.length, 2);
  const mixed = await execute(sales, 'Total Amount by Area where Area = A OR Area = B AND Amount > 10');
  assert.deepStrictEqual(mixed.operation.rows, [
    {Area:'B', 'Total Amount':50},
    {Area:'A', 'Total Amount':20},
  ]);
  const inventory = [['Site','Quantity','Cost'], ['A',3,7], ['A',2,9], ['B',2,4]];
  const value = await execute(inventory, 'Calculate total value by Site as the sum of Quantity times Cost');
  assert.strictEqual(value.operation.rows[0][value.operation.columns[1]], 39);
  assert.strictEqual(inventory[0].length, 3);
}
run().catch(error => { console.error(error); process.exitCode = 1; });
