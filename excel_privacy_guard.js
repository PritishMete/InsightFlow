(function () {
  "use strict";

  const uuid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
  const workspaceId = new RegExp("^(?:" + uuid + "|org_[0-9a-f]{32})$", "i");
  const datasetId = /^ds_[0-9a-f]{64}$/;
  const workingCopyId = /^wc_(?:[0-9a-f]{32}|dg_[0-9a-f]{29})$/;
  const error = "Outbound Excel privacy guard rejected the request.";

  // The worksheet writer has one network operation. Only identities from the
  // authorization context and its fixed action belong in the body or URL.
  function authorizeWorksheetPayload(payload) {
    if (!payload || !Object.hasOwn(payload, "workspace_id") ||
        !Object.hasOwn(payload, "action")) {
      throw new Error(error);
    }
    const { workspace_id: workspace, action, resource_id: resource } = payload;
    if (typeof workspace !== "string" || !workspaceId.test(workspace)) {
      throw new Error(error);
    }
    const keys = Object.keys(payload);
    if (action === "worksheet.create" && keys.length === 2) {
      return JSON.stringify({ workspace_id: workspace, action });
    }
    if (keys.length === 3 && Object.hasOwn(payload, "resource_id") &&
        typeof resource === "string" &&
        ((action === "excel.mutate.original" && datasetId.test(resource)) ||
         (action === "excel.mutate.working_copy" && workingCopyId.test(resource)))) {
      return JSON.stringify({ workspace_id: workspace, action, resource_id: resource });
    }
    throw new Error(error);
  }

  function authorizationEndpoint(base) {
    const url = new URL(base);
    if (url.protocol !== "https:" || url.username || url.password ||
        url.pathname !== "/" || url.search || url.hash) {
      throw new Error(error);
    }
    return url.origin + "/v1/authz/check";
  }

  window.insightflowExcelPrivacy = Object.freeze({
    authorizeWorksheetPayload,
    authorizationEndpoint,
  });

  window.insightflowSecureExcelPrivacyReady = function (backendOrigin) {
    try {
      authorizationEndpoint(backendOrigin);
      return window.__isOfficeHost === true &&
        window.insightflowRequireMutationAuthorization?.privacyGuard === window.insightflowExcelPrivacy &&
        typeof window.getInsightFlowSourceData === "function" &&
        typeof window.executeSecureExcelQuery === "function" &&
        typeof window.jsWriteQualityReportWorksheet === "function";
    } catch (_) {
      return false;
    }
  };
})();
