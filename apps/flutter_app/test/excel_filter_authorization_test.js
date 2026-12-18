const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

async function main() {
  const requests = [], outputs = [];
  let response = () => ({status: 200}), reads = 0, runs = 0;
  const values = [["AuditHeader", "Note"], ["AuditCell", "=1+1"], ["Other", -5]];
  const source = {id: "id", name: "AuditBook", load() {}, getRange(address) {
    assert.equal(address, "C3:D5");
    return {
      getRow(i) { assert.equal(i, 0); return {values: [values[0]], load() {}}; },
      rowCount: 3, columnCount: 2, values,
      load(key) { if (key === "values") reads++; }
    };
  }};
  const workbook = {
    settings: {getItemOrNullObject() {
      return {load() {}, value: JSON.stringify({id: "id", name: "AuditBook", rangeAddress: "AuditBook!C3:D5"})};
    }},
    worksheets: {
      getItemOrNullObject() { return source; }, load() {},
      items: [{name: "RESULT"}, source],
      add(name) {
        const written = [];
        outputs.push(written);
        this.items.push({name});
        return {activate() {}, getRangeByIndexes(start) {
          return {format: {font: {}}, select() {},
            set values(matrix) { matrix.forEach((row, i) => written[start + i] = Array.from(row)); }
          };
        }};
      }
    }
  };
  const window = {};
  const context = vm.createContext({
    window, console, URL,
    fetch: async (url, options) => { requests.push({url, options}); return response(); },
    Excel: {run: async fn => { runs++; return fn({workbook, sync: async () => {}}); }}
  });
  for (const file of ["excel_privacy_guard.js", "excel_authorization_guard.js", "excel_helper.js"]) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, "../web", file), "utf8"), context);
  }
  window._onOfficeReady();
  const workspaceId = "org_" + "1".repeat(32);
  const prepare = () => window.insightflowSetMutationAuthorization(
    "token", workspaceId, "", "worksheet.create", "https://backend.example");
  const filter = (value = "AuditCell", operator = "equals") =>
    window.jsExecuteLocalFilterQuery(JSON.stringify({
      sourceSheet: "AuditBook", requestedSheetName: "Result",
      steps: [{column: "AuditHeader", operator, value}]
    }));
  const fallback = (createOnly = true) => window.jsWriteQueryResultToSheet(JSON.stringify({
    createOnly, filterOutput: true, targetSheetName: "Result",
    columns: ["same", "same"], rows: [["A", -1]]
  }));
  assert.equal((await filter()).success, false);
  assert.equal(requests.length, 0);
  prepare();
  response = () => ({status: 403});
  assert.equal((await filter()).success, false);
  assert.equal((await fallback()).success, false);
  response = () => { throw Error("offline"); };
  assert.equal((await filter()).success, false);
  response = () => { window.insightflowClearMutationAuthorization(); return {status: 200}; };
  assert.equal((await filter()).success, false);
  assert.equal(runs, 0);
  assert.equal(requests.length, 4);
  response = () => ({status: 200});
  prepare();
  assert.deepEqual(JSON.parse(await window.getInsightFlowSourceData(null, true)), [values[0]]);
  assert.equal(reads, 0);
  assert.equal((await filter()).sheetName, "Result_2");
  assert.equal(reads, 1);
  assert.deepEqual(outputs[0], [values[0], ["AuditCell", "'=1+1"]]);
  assert.equal((await fallback(false)).success, false);
  assert.equal((await fallback()).sheetName, "Result_3");
  assert.deepEqual(outputs[1], [["same", "same"], ["A", -1]]);
  assert.equal((await filter("AuditCell", "not_equals")).rowCount, 1);
  assert.deepEqual(outputs[2][1], ["Other", -5]);
  assert.equal((await filter("NoMatch")).success, false);
  source.id = "replacement";
  assert.equal((await filter()).success, false);
  assert.equal(outputs.length, 3);
  assert.equal(requests.length, 9);
  for (const {url, options} of requests) {
    assert.equal(url, "https://backend.example/v1/authz/check");
    assert.deepEqual(JSON.parse(options.body), {workspace_id: workspaceId, action: "worksheet.create"});
    assert.doesNotMatch(JSON.stringify(options), /Audit|Result|Note|Other/);
  }
  console.log("excel_filter_authorization_test: PASS");
}

main().catch(err => { console.error(err); process.exitCode = 1; });
