const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
let output;
const self = {postMessage: v => {output = JSON.parse(v);}};
vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../web/excel_scan_worker.js'),'utf8'),{self});
function check(rows) {
  self.onmessage({data: JSON.stringify(rows)});
  return output;
}
const rows = [['ID','Status','Price'],[1,' A ',0],[2,'A',0],['','',''],[3,'\u200b',null]];
const a = check(rows);
assert.deepEqual(a.missing_values,{ID:0,Status:1,Price:1});
assert.deepEqual(a.duplicate_values,{ID:0,Status:1,Price:1});
assert.deepEqual(check(rows), a);
rows[1][1]='B';
assert.equal(check(rows).unique_values.Status,2);
rows.pop();
assert.equal(check(rows).missing_values.Price,0);
assert.equal(check([['A','A'],[1,2]]),null);
assert.equal(check([['__proto__'],[true],['TRUE']]).duplicate_values.__proto__,1);
console.log('Incremental column counts passed.');
