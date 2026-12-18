# Excel secure-local processing and audit

The Excel scan panel reports the local execution policy only when the authorized
Excel task pane recognizes the workbook host, the guarded worksheet writer,
the local worksheet reader and query engine, an authorized workspace identifier,
and a valid HTTPS backend origin. Missing or mismatched components keep both
the scan control and scan handler blocked. The panel's **Privacy audit: Ready**
describes the required runtime controls. It does not report a completed network
capture or certify Office, other applications, or the production deployment.

## Request inventory

| Phase | Application request or operation | Workbook provenance |
| --- | --- | --- |
| Startup | Task-pane HTML, build assets, Flutter runtime/fonts and Microsoft Office.js. Optional sign-in SDKs are loaded when needed. | No workbook fields |
| Startup and background | Best-effort `GET /health` warmup and frontend heartbeat `GET /ping` where enabled. | Fixed paths, no workbook fields |
| Sign-in and authorization | Supabase identity/session validation and refresh, optional provider/captcha requests, Excel handoff POSTs under `/v1/excel-auth/handoff/` (create, claim, complete, cancel), and backend `GET /v1/authz/me` plus pending invitations when required. Existing sanitized authentication diagnostics can use `POST /v1/admin/events` or anonymous diagnostics. | Account/session, scoped authorization and allowlisted operational metadata only. Audit captures do not inspect credential fields or auth bodies. |
| Scan | Office.js reads the persisted selection or named worksheet. In-page profiling computes missing values, duplicates, key choices and the report. Large ranges may load the static `GET /excel_scan_worker.js` resource. Worker messages contain local in-memory rows and are not HTTP requests. | Report data and rows stay within Excel/task-pane processing |
| Immediately after scan | The writer issues a fresh `POST /v1/authz/check` with the authenticated workspace reference and fixed `worksheet.create` action. The outbound guard rejects other fields and redirects. The authorized Office.js writer creates or updates the separate report, then opens chat. | The request contains no workbook, sheet, row, column, filename or query. Office.js receives the report for the workbook write. |
| Chat and follow-up | Supported analytical operations execute the local planner and engine. Unsupported workbook operations do not fall back to remote AI. Explicit worksheet creation uses fresh authorization. Explicit Excel mutation workflows may register a protected original, check its resource permissions or request a working copy via `/v1/authz/datasets/register`, `/v1/authz/check` and `/v1/authz/working-copies` with opaque IDs. Optional currency conversion reads fixed USD quotes via `GET /currency/rates`. | Identifiers are scoped or derived through the existing digest. Public quote targets are fixed independently of the worksheet and query. |

This is an inventory of repository-owned edges. Office host synchronization,
resource loads outside the JavaScript wrappers, redirects, and background
requests in other contexts require an independent capture. Managed dataset and
explicit cloud upload workflows are separate from this Excel scan.

## Synthetic audit

1. Run `node apps/flutter_app/test/excel_privacy_audit_test.js` for the
   automated contract. It exercises the local profiling and query code, the
   real authorization request builder and synthetic leak rejection.
2. After an approved deployment, first use a synthetic workbook named
   `AuditWorkbookF4M7.xlsx` with a sheet named `AuditWorksheetS5N3`.
   Add header `AuditHeaderZ9K6`, cells `AuditCellB8R2` and
   `AuditSyntheticValueQ4P1`, and use a synthetic query containing
   `AuditQueryQ7K2`. No real workbook or query belongs in this audit.
3. If the Excel host exposes a developer inspector, explicitly load the
   reviewed `test/excel_privacy_audit.js` observer in the authenticated
   synthetic task pane before the scan. It is deliberately excluded from
   production web assets. Run
   `const audit = insightflowSyntheticPrivacyAudit.install(window)`.
   Record `audit.report()` after the synthetic scan and query, then call
   `audit.stop()`. The observer covers task-pane fetch, XHR and beacons
   installed after it starts. It blocks detected fixture content and opaque
   or unclassified requests. Use the developer network inspector to check
   static resources and coverage gaps without exporting request headers,
   authentication bodies, URLs with parameters or raw payloads.
4. Record the scrubbed endpoint, request type, dispatch flag, detection
   flags, and result only. The observer does not persist audit payloads or
   credentials. An unavailable inspector, opaque transport or incomplete
   capture leaves live privacy **unverified**. Test Myntra only after the
   synthetic host audit passes.

The source workbook is preserved. This change does not change authentication,
authorization decisions, or the approval needed for a merge or deployment.
