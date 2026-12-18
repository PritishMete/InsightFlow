(function () {
  "use strict";

  let mutationAuthorization = null;
  const privacyGuard = window.insightflowExcelPrivacy;

  window.insightflowSetMutationAuthorization = function (
    idToken,
    workspaceId,
    resourceId,
    action,
    backendBaseUrl
  ) {
    mutationAuthorization = {
      idToken: String(idToken || ""),
      workspaceId: String(workspaceId || ""),
      resourceId: String(resourceId || ""),
      action: String(action || ""),
      backendBaseUrl: String(backendBaseUrl || ""),
    };
  };

  window.insightflowClearMutationAuthorization = function () {
    mutationAuthorization = null;
  };

  window.insightflowRequireMutationAuthorization = async function (resourceIdOverride, actionOverride) {
    // A workspace grant may only be requested by an explicit create writer.
    const initial = mutationAuthorization;
    if (initial && (initial.action === "worksheet.create" || actionOverride === "worksheet.create") &&
        (initial.action !== actionOverride || initial.resourceId || resourceIdOverride)) {
      return false;
    }
    const authz = mutationAuthorization
      ? {
          ...mutationAuthorization,
          resourceId: String(resourceIdOverride || mutationAuthorization.resourceId),
          action: String(actionOverride || mutationAuthorization.action),
        }
      : null;
    const workspaceScopedAction = authz && authz.action === "worksheet.create";
    if (
      !authz ||
      !authz.idToken ||
      !authz.workspaceId ||
      (!authz.resourceId && !workspaceScopedAction) ||
      !authz.action ||
      !authz.backendBaseUrl
    ) {
      return false;
    }

    try {
      const headers = {
        "Authorization": "Bearer " + authz.idToken,
        "Content-Type": "application/json",
        "X-InsightFlow-Workspace-ID": authz.workspaceId,
      };
      const body = {
        workspace_id: authz.workspaceId,
        action: authz.action,
      };
      if (authz.resourceId) {
        headers["X-InsightFlow-Resource-ID"] = authz.resourceId;
        body.resource_id = authz.resourceId;
      }
      const authorizedBody = privacyGuard.authorizeWorksheetPayload(body);
      const response = await fetch(
        privacyGuard.authorizationEndpoint(authz.backendBaseUrl),
        {
          method: "POST",
          headers: headers,
          body: authorizedBody,
          credentials: "omit",
          cache: "no-store",
          redirect: "error",
        }
      );
      return response.status === 200 && initial === mutationAuthorization;
    } catch (_) {
      // Fail closed: no network response means no Excel mutation.
      return false;
    }
  };
  Object.defineProperty(window.insightflowRequireMutationAuthorization, "privacyGuard", {
    value: privacyGuard,
  });
})();
