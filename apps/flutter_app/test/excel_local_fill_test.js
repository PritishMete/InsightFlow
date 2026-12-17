const assert = require('assert');
const fs = require('fs');
const vm = require('vm');
const path = require('path');

async function test() {
  const data = [['ID', 'Amount'], [1, 7], [2, '']];
  const load = () => {};
  const range = {address:'Source!B2:C4', rowCount:3, columnCount:2, load};
  const source = {id:'s', name:'Source', load, getRange: () => range};
  let output, created = 0;
  const sheets = {
    load, items:[{name:'Filled_Data'}],
    getActiveWorksheet: () => ({name:'Quality_Report', load}),
    getItemOrNullObject: () => source,
    add(name) {
      created++;
      assert.equal(name, 'Filled_Data_2');
      return {activate:load, getRangeByIndexes: () => ({
        copyFrom(src,type) {
          assert.strictEqual(src,range);
          if(type==='Values') output = data.map(r=>r.slice());
        },
        getCell(r,c) {return {set values(m){output[r][c]=m[0][0];}};}
      })};
    }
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

  const apply = v => api.jsWriteQueryResultToSheet(JSON.stringify({
    fillSource:'Source', fillPatches:[[2,1,v]], height:3, columns:data[0],
    createOnly:true, targetSheetName:'Filled_Data'
  }));
  assert(!(await apply('=1')).success);
  const result = await apply(7);
  assert(result.success,result.error);
  assert.equal(output[2][1],7);
  assert.equal(data[2][1],'');
  assert.equal(created,1);
}
test().catch(e=>{console.error(e);process.exitCode=1;});
