(function (root) {
  "use strict";

  // Loaded on demand for the developer audit and imported by its Node tests.
  // Loading this file alone does not install an observer.
  const fixture = Object.freeze({
    header: "AuditHeaderZ9K6",
    cell: "AuditCellB8R2",
    value: "AuditSyntheticValueQ4P1",
    query: "Count records by AuditHeaderZ9K6",
    worksheet: "AuditWorksheetS5N3",
    workbook: "AuditWorkbookF4M7.xlsx",
  });
  const knownPaths = new Set([
    "/health", "/ping", "/excel_scan_worker.js", "/currency/rates",
    "/v1/authz/check", "/v1/authz/me", "/v1/authz/datasets/register",
    "/v1/authz/working-copies", "/v1/admin/events", "/v1/diagnostics/events",
    "/v1/authz/invitations/pending",
    "/auth/v1/user", "/auth/v1/token",
  ]);
  const methods = new Set(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]);
  const diagnosticHeaders = new Set([
    "authorization", "cookie", "set-cookie", "apikey", "proxy-authorization",
  ]);

  function normalize(value) {
    let decoded = value;
    for (let pass = 0; pass < 2; pass += 1) {
      try { decoded = decodeURIComponent(decoded.replace(/\+/g, " ")); }
      catch (_) { break; }
    }
    return decoded.replace(/\\u([0-9a-f]{4})/gi,
      (_, hex) => String.fromCharCode(parseInt(hex, 16))).toLowerCase();
  }

  function install(target) {
    const events = [];
    const hostPlatform = /win/i.test(String(target.navigator?.userAgentData?.platform || target.navigator?.platform || ""))
      ? "Windows" : /mac/i.test(String(target.navigator?.platform || "")) ? "macOS" : "other";
    const allowedOrigins = new Set([
      target.location.origin,
      "https://insightflow-api.jaiphotoshoot.workers.dev",
      "https://waicgx6cdisw2ahaxka4yb2kfu0tlxau.lambda-url.ap-southeast-2.on.aws",
      "https://zfdgwnipdyrpbardqoql.supabase.co",
    ]);
    function detect(value) {
      const text = normalize(value);
      const has = (token) => text.includes(token.toLowerCase());
      return {
        markerDetected: has(fixture.header) || has(fixture.cell),
        rawValuesDetected: has(fixture.cell) || has(fixture.value),
        columnNamesDetected: has(fixture.header),
        queryTextDetected: has(fixture.query) || has("AuditQueryQ7K2"),
        workbookNameDetected: has(fixture.workbook),
        worksheetNameDetected: has(fixture.worksheet),
        credentialsOrTokensDetected: false,
      };
    }

    function combine(detection, next) {
      for (const field of Object.keys(detection)) detection[field] ||= next[field];
    }

    function describe(address, method) {
      let url;
      try { url = new URL(address, target.location.href); } catch (_) {}
      const endpoint = url && allowedOrigins.has(url.origin) && knownPaths.has(url.pathname)
        ? url.origin + url.pathname : "[unclassified endpoint]";
      return {
        endpoint,
        requestType: methods.has(method) ? method : "OTHER",
        authBody: Boolean(url?.pathname.startsWith("/auth/")),
        detection: detect([url?.origin, url?.pathname, url?.search].join(" ")),
      };
    }

    function inspect(request, transport, body) {
      const { endpoint, requestType, authBody, detection } = request;
      // Never inspect browser-supplied headers, auth bodies or responses.
      const inspectable = !authBody && (body == null || typeof body === "string");
      if (inspectable && typeof body === "string") combine(detection, detect(body));
      // Credential-bearing transport headers are detected by name only. They
      // are never read or persisted and do not make the workbook payload a
      // privacy failure by themselves.
      const leak = Object.entries(detection)
        .filter(([field]) => field !== "credentialsOrTokensDetected")
        .some(([, value]) => value);
      const requestOccurred = !leak && endpoint !== "[unclassified endpoint]" &&
        (inspectable || authBody);
      events.push(Object.freeze({
        endpoint, requestType, timestamp: new Date().toISOString(), hostPlatform, transport, requestOccurred, ...detection,
        payloadInspected: inspectable,
        result: leak || !requestOccurred ? "fail" : inspectable ? "pass" : "unverified",
      }));
      return requestOccurred;
    }

    function inspectHeaders(request, headers) {
      if (!headers) return;
      const supplied = new Headers(headers);
      for (const name of supplied.keys()) {
        if (diagnosticHeaders.has(name)) {
          request.detection.credentialsOrTokensDetected = true;
        } else {
          combine(request.detection, detect(name + " " + supplied.get(name)));
        }
      }
    }

    const fetch = target.fetch;
    const xhr = target.XMLHttpRequest?.prototype;
    const open = xhr?.open;
    const send = xhr?.send;
    const setHeader = xhr?.setRequestHeader;
    const beacon = target.navigator?.sendBeacon;
    const requests = new WeakMap();
    target.fetch = async function (input, options) {
      const request = typeof input === "object" && input !== null && "url" in input;
      const address = request ? input.url : String(input);
      const method = String(options?.method ?? (request ? input.method : "GET")).toUpperCase();
      const summary = describe(address, method);
      let body = options?.body;
      if (body == null && request && input.body) {
        if (!summary.authBody) {
          try { body = await input.clone().text(); } catch (_) { body = {}; }
        }
      }
      if (body instanceof URLSearchParams) body = body.toString();
      inspectHeaders(summary, options?.headers ?? (request ? input.headers : null));
      if (!inspect(summary, "fetch", body)) {
        throw new Error("Synthetic privacy audit blocked a request.");
      }
      return fetch.apply(this, arguments);
    };
    if (xhr) {
      xhr.open = function (method, url) {
        requests.set(this, describe(url, String(method).toUpperCase()));
        return open.apply(this, arguments);
      };
      xhr.setRequestHeader = function (name, value) {
        const request = requests.get(this);
        if (request && diagnosticHeaders.has(String(name).toLowerCase())) {
          request.detection.credentialsOrTokensDetected = true;
        } else if (request) {
          combine(request.detection, detect(String(name) + " " + String(value)));
        }
        return setHeader.apply(this, arguments);
      };
      xhr.send = function (body) {
        const request = requests.get(this);
        requests.delete(this);
        if (!request || !inspect(request, "xhr", body)) {
          throw new Error("Synthetic privacy audit blocked a request.");
        }
        return send.apply(this, arguments);
      };
    }
    if (beacon) {
      target.navigator.sendBeacon = function (address, body) {
        return inspect(describe(address, "POST"), "beacon", body) && beacon.apply(this, arguments);
      };
    }
    return Object.freeze({
      report: () => Object.freeze({
        requestOccurred: events.some((event) => event.requestOccurred),
        requests: Object.freeze([...events]),
        result: events.some((event) => event.result === "fail") ? "fail" :
          events.some((event) => event.result === "unverified") ? "unverified" : "pass",
      }),
      stop() {
        target.fetch = fetch;
        if (xhr) {
          xhr.open = open;
          xhr.send = send;
          xhr.setRequestHeader = setHeader;
        }
        if (beacon) target.navigator.sendBeacon = beacon;
      },
    });
  }

  if (typeof module !== "undefined") module.exports = { fixture, install };
  else {
    let active;
    root.insightflowStartSyntheticPrivacyAudit = function () {
      if (root.__isOfficeHost !== true || active) return false;
      active = install(root);
      return true;
    };
    root.insightflowFinishSyntheticPrivacyAudit = function (operationsCompleted) {
      if (!active) return JSON.stringify({ result: "unverified", requests: [] });
      const report = active.report();
      active.stop();
      active = null;
      const sawAuthorization = report.requests.some((request) =>
        request.requestOccurred && request.payloadInspected &&
        request.requestType === "POST" && request.endpoint.endsWith("/v1/authz/check")
      );
      return JSON.stringify({
        result: report.result === "fail" ? "fail" :
          operationsCompleted && sawAuthorization ? report.result : "unverified",
        requests: report.requests.map(({ transport, result, ...metadata }) => metadata),
      });
    };
  }
})(globalThis);
