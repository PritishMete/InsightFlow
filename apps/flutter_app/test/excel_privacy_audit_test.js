const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const { fixture, install } = require("../web/excel_privacy_audit");
const origin = "https://waicgx6cdisw2ahaxka4yb2kfu0tlxau.lambda-url.ap-southeast-2.on.aws";
const endpoint = origin + "/v1/authz/check";

async function checkBrowserLifecycle() {
  const original = async () => ({ status: 200 });
  const ctx = vm.createContext({
    __isOfficeHost: false, location: { origin, href: origin + "/" },
    fetch: original, URL, URLSearchParams, Headers,
  });
  vm.runInContext(fs.readFileSync(path.join(__dirname, "../web/excel_privacy_audit.js"), "utf8"), ctx);
  assert.equal(ctx.fetch, original, "loading does not start diagnostics");
  assert.equal(ctx.insightflowStartSyntheticPrivacyAudit(), false, "inert outside Excel");
  ctx.__isOfficeHost = true;
  assert.equal(ctx.insightflowStartSyntheticPrivacyAudit(), true);
  assert.equal(ctx.insightflowStartSyntheticPrivacyAudit(), false, "no overlapping audit");
  assert.equal(JSON.parse(ctx.insightflowFinishSyntheticPrivacyAudit(true)).result, "unverified");
  assert.equal(ctx.fetch, original, "restores the original transport");

  assert.equal(ctx.insightflowStartSyntheticPrivacyAudit(), true);
  await ctx.fetch(endpoint, { method: "POST", body: '{"action":"worksheet.create"}' });
  const summary = JSON.parse(ctx.insightflowFinishSyntheticPrivacyAudit(true));
  assert.equal(summary.result, "pass");
  assert.deepEqual(summary.requests.map((r) => [r.endpoint, r.requestType]), [[endpoint, "POST"]]);
  assert.equal(summary.requests[0].rawValuesDetected, false);
  assert.equal(summary.requests[0].columnNamesDetected, false);
  assert.equal(summary.requests[0].queryTextDetected, false);
  assert.equal(typeof summary.requests[0].timestamp, "string");
  assert.equal(summary.requests[0].credentialsOrTokensDetected, false);
  assert.equal(ctx.fetch, original);
}

async function main() {
  await checkBrowserLifecycle();
  let count = 0;
  let stats;
  const window = {
    location: { href: origin + "/", origin },
    __isOfficeHost: true,
    fetch: async () => { count++; return { status: 200 }; },
    getInsightFlowSourceData() {},
    jsWriteQualityReportWorksheet() {},
  };
  const audit = install(window);
  const context = vm.createContext({
    window, URL, fetch: (...args) => window.fetch(...args),
    self: { postMessage: (value) => { stats = JSON.parse(value); } },
  });
  function load(file) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, "../web", file), "utf8"), context);
  }
  load("excel_privacy_guard.js");
  load("excel_secure_query.js");
  assert.equal(window.insightflowSecureExcelPrivacyReady(origin), false);
  load("excel_authorization_guard.js");
  assert.equal(window.insightflowSecureExcelPrivacyReady(origin), true);
  assert.equal(window.insightflowSecureExcelPrivacyReady(origin + "?filename=" + fixture.workbook), false);

  const allowed = { workspace_id: "org_" + "1".repeat(32), action: "worksheet.create" };
  const guard = window.insightflowExcelPrivacy;
  guard.authorizeWorksheetPayload(allowed);
  for (const body of [
    { ...allowed, nested: { arbitrary: [fixture.cell] } },
    { ...allowed, columns: [fixture.header] },
    { ...allowed, text: fixture.query },
    { ...allowed, resource_id: fixture.worksheet },
    { ...allowed, workspace_id: fixture.header },
    { ...allowed, action: fixture.query },
    { ...allowed, file_name: fixture.workbook },
  ]) {
    assert.throws(() => guard.authorizeWorksheetPayload(body),
      { message: "Outbound Excel privacy guard rejected the request." });
  }
  window.insightflowSetMutationAuthorization("example", fixture.cell, "", "worksheet.create", origin);
  assert.equal(await window.insightflowRequireMutationAuthorization(null, "worksheet.create"), false);

  const rows = [[fixture.header, "Status"], [fixture.cell, "A"], [fixture.value, "B"]];
  const original = JSON.stringify(rows);
  load("excel_scan_worker.js");
  context.self.onmessage({ data: original });
  assert.equal(stats.unique_values[fixture.header], 2);
  assert.equal(count, 0, "local scan makes no provider request");
  assert.equal(audit.report().requestOccurred, false);

  const result = JSON.parse(await window.executeSecureExcelQuery(JSON.stringify({
    rows: [[fixture.header], [fixture.cell], [fixture.value]], query: fixture.query,
  })));
  assert.equal(result.success, true);
  assert.equal(result.source_mutated, false);
  assert.equal(JSON.stringify(rows), original);
  assert.equal(count, 0, "local query makes no provider request");

  window.insightflowSetMutationAuthorization("example", allowed.workspace_id, "", "worksheet.create", origin);
  assert.equal(await window.insightflowRequireMutationAuthorization(null, "worksheet.create"), true);
  assert.equal(count, 1, "report authorization is the sole observed send");
  assert.equal(audit.report().requests[0].endpoint, endpoint);

  for (const [url, options, evidence] of [
    [endpoint, { method: "POST", body: JSON.stringify({ arbitrary: fixture.cell }) }, "rawValuesDetected"],
    [endpoint + "?region=" + encodeURIComponent(fixture.header), {}, "columnNamesDetected"],
    [endpoint, { method: "POST", body: JSON.stringify({ text: fixture.query }) }, "queryTextDetected"],
    [endpoint + "?worksheet=" + fixture.worksheet, {}, "worksheetNameDetected"],
    [endpoint, { method: "POST", body: fixture.workbook }, "workbookNameDetected"],
  ]) {
    await assert.rejects(window.fetch(url, options), /Synthetic privacy audit blocked/);
    const last = audit.report().requests.at(-1);
    assert.equal(last[evidence], true);
    assert.equal(last.requestOccurred, false);
    assert.equal(last.result, "fail");
  }
  assert.equal(count, 1);
  const report = JSON.stringify(audit.report());
  for (const value of Object.values(fixture)) assert.equal(report.includes(value), false);
  assert.equal(report.includes("example"), false);
  assert.equal(audit.report().requests[1].markerDetected, true);
  audit.stop();
  console.log("excel_privacy_audit_test: PASS");
}
main().catch((error) => { console.error(error); process.exitCode = 1; });
