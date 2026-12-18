const fs = require("fs");
const path = require("path");
const vm = require("vm");
const assert = require("assert");

const source = fs.readFileSync(
  path.join(__dirname, "..", "web", "excel_authorization_guard.js"),
  "utf8"
);

const privacySource = fs.readFileSync(
  path.join(__dirname, "..", "web", "excel_privacy_guard.js"),
  "utf8"
);
const workspaceId = "org_" + "1".repeat(32);
const datasetId = "ds_" + "a".repeat(64);

function createGuardHarness() {
  const requests = [];
  let status = 200;
  const context = {
    window: {},
    URL,
    fetch: async (url, options) => {
      requests.push({ url, options });
      return { status };
    },
  };
  vm.createContext(context);
  vm.runInContext(privacySource, context);
  vm.runInContext(source, context);
  return {
    window: context.window,
    requests,
    setStatus(value) { status = value; },
  };
}

async function main() {
  const harness = createGuardHarness();

  // No authorization context fails closed.
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );
  assert.strictEqual(harness.requests.length, 0);

  // A separate report worksheet is protected by the workspace worksheet.create permission.
  harness.window.insightflowSetMutationAuthorization(
    "test-access-token",
    workspaceId,
    "",
    "worksheet.create",
    "https://backend.example"
  );
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );
  assert.strictEqual(await harness.window.insightflowRequireMutationAuthorization("source", "worksheet.create"), false);
  assert.strictEqual(harness.requests.length, 0);
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(null, "worksheet.create"),
    true
  );
  assert.strictEqual(harness.requests.length, 1);
  assert.strictEqual(
    harness.requests[0].url,
    "https://backend.example/v1/authz/check"
  );
  const workspaceHeaders = harness.requests[0].options.headers;
  assert.strictEqual(workspaceHeaders["X-InsightFlow-Workspace-ID"], workspaceId);
  assert.strictEqual(workspaceHeaders["X-InsightFlow-Resource-ID"], undefined);
  const workspaceBody = JSON.parse(harness.requests[0].options.body);
  assert.strictEqual(workspaceBody.workspace_id, workspaceId);
  assert.strictEqual(workspaceBody.action, "worksheet.create");
  assert.strictEqual(workspaceBody.resource_id, undefined);

  // Empty resource IDs must never authorize source mutations.
  harness.window.insightflowSetMutationAuthorization(
    "test-access-token",
    workspaceId,
    "",
    "excel.mutate.original",
    "https://backend.example"
  );
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );
  assert.strictEqual(harness.requests.length, 1);

  // Existing resource-scoped mutations retain the original request contract.
  harness.window.insightflowSetMutationAuthorization(
    "test-access-token",
    workspaceId,
    datasetId,
    "excel.mutate.original",
    "https://backend.example"
  );
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    true
  );
  const scopedRequest = harness.requests[1];
  assert.strictEqual(scopedRequest.options.headers["X-InsightFlow-Resource-ID"], datasetId);
  assert.strictEqual(
    JSON.parse(scopedRequest.options.body).resource_id,
    datasetId
  );

  // Backend denial is still enforced.
  harness.setStatus(403);
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );

  console.log("excel_authorization_guard_test: PASS");
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
