"""Credential-free CORS for the sandbox. An opaque origin proves no identity."""
from starlette.datastructures import Headers
from starlette.middleware.cors import CORSMiddleware

CREATE = "/v1/excel-auth/handoff/create"
CLAIM = "/v1/excel-auth/handoff/claim"
REPORT_POSTS = {CREATE, CLAIM, "/v1/diagnostics/sessions", "/v1/diagnostics/events"}
# Exact startup reads from ManagementShell. No nested profiles or mutations.
READS = {
    "/v1/authz/me",
    "/v1/authz/invitations/pending",
    "/v1/authz/management",
    "/v1/authz/management/overview",
    "/v1/authz/management/locations",
    "/v1/authz/management/sections",
    "/v1/authz/management/people",
    "/v1/authz/management/assignments",
    "/v1/authz/management/data-access/catalog",
}


def is_report_post(scope):
    # Never accept ambient authority. The normal route still validates
    # independent capabilities, transaction expiry and single-use claims.
    if scope.get("method") != "POST" or scope.get("path") not in REPORT_POSTS:
        return False
    headers = Headers(scope=scope)
    return (headers.getlist("origin") == ["null"]
            and "cookie" not in headers and "authorization" not in headers
            and len(headers.getlist("content-type")) == 1
            and headers.get("content-type", "").split(";")[0].strip() == "application/json")


class PowerBICors:
    def __init__(self, app):
        self.app = app
        self.public = CORSMiddleware(
            app, allow_origins=["*"], allow_credentials=False,
            allow_methods=["GET", "POST"], allow_headers=["Authorization", "Content-Type",
                "X-InsightFlow-Workspace-ID", "X-InsightFlow-Resource-ID"],
        )

    async def __call__(self, scope, receive, send):
        if scope["type"] == "http":
            headers = Headers(scope=scope)
            if headers.getlist("origin") == ["null"] and "cookie" not in headers:
                path = scope["path"]
                preflight = scope["method"] == "OPTIONS"
                method = headers.get("access-control-request-method") if preflight else scope["method"]
                requested = {h.strip().lower() for h in
                             headers.get("access-control-request-headers", "").split(",")}
                # Claim is authenticated by the existing single-use capability in the body.
                if path in REPORT_POSTS and method == "POST":
                    allowed = ("content-type" in requested if preflight else
                               is_report_post(scope))
                elif path in READS and method == "GET":
                    allowed = ("authorization" in requested if preflight else
                               headers.get("authorization", "").startswith("Bearer "))
                else:
                    allowed = False
                if allowed:
                    return await self.public(scope, receive, send)
        return await self.app(scope, receive, send)
