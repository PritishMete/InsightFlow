const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
async function test() {
  let allowed = false;
  const writes = [], charts = [], names = [];
  const range = () => ({
    format:{font:{},fill:{}},merge(){},getRow:range,
    set values(v){writes.push(v);}
  });
  const sheets = {load(){},items:[{name:'Business_Dashboard'}],add(name) {
    names.push(name);
    return {getRange:range,activate(){},charts:{add(type) {
      charts.push(type);return {title:{},legend:{},setPosition(){}};
    }}};
  }};
  const window = {waitForOfficeReady:async()=>{},insightflowRequireMutationAuthorization:async()=>allowed};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../web/excel_sales_reports.js'),'utf8'),
    {window,Excel:{run:f=>f({workbook:{worksheets:sheets},sync:async()=>{}})}});
  const run = kind => window.writeLocalSalesReport(JSON.stringify({kind,
    used:2,skipped:0,total:20,measure:'Sales',currency:'',
    tables:[{heading:'Sales',rows:[['=A1',20],['B',0]]}]}));
  assert.equal(names.length,0);
  await run('dashboard');
  assert.equal(names.length,0);
  allowed=true;
  await run('scan');
  assert.equal(names.length,0);
  await run('dashboard');
  assert.equal(writes.at(-1)[0][0],"'=A1");
  await run('trend');
  assert.deepEqual(names,['Business_Dashboard_2','Sales_Trends']);
  assert.deepEqual(charts,['ColumnClustered','LineMarkers']);
  console.log('Report authorization, sheet names, literal categories and chart types passed');
}
test().catch(e=>{console.error(e);process.exitCode=1;});
