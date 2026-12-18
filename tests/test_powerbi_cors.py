from fastapi import FastAPI
from security_hardening import OriginProtectionMiddleware
from fastapi.testclient import TestClient
from starlette.middleware.cors import CORSMiddleware
from core.powerbi_cors import PowerBICors, CREATE, CLAIM, READS


app = FastAPI()
app.add_middleware(OriginProtectionMiddleware)
app.add_middleware(CORSMiddleware, allow_origins=["https://example.org"])
app.add_middleware(PowerBICors)
client = TestClient(app)
allow = "access-control-allow-origin"


def test_only_scoped_preflights():
    for path, method, header in [(CREATE, "POST", "Content-Type"), (CLAIM, "POST", "Content-Type"),
                                 *((p, "GET", "Authorization,X-InsightFlow-Workspace-ID") for p in READS)]:
        headers = {"origin": "null", "access-control-request-method": method,
                   "access-control-request-headers": header}
        assert client.options(path, headers=headers).headers[allow] == "*"
        for other in ["/v1/excel-auth/handoff/complete", "/admin", path + "/"]:
            assert allow not in client.options(other, headers=headers).headers
        for bad in [{"origin": "https://other.org"}, {"access-control-request-method": "DELETE"},
                    {"access-control-request-headers": "x-other"}]:
            assert allow not in client.options(path, headers=headers | bad).headers


def test_no_ambient_access_or_auth_bypass():
    for path in READS:
        headers = {"origin": "null", "authorization": "Bearer test"}
        response = client.get(path, headers=headers)
        assert response.status_code == 404  # no synthetic success from middleware
        assert response.headers[allow] == "*"
        assert "access-control-allow-credentials" not in response.headers
        assert allow not in client.get(path, headers={"origin": "null"}).headers
        assert allow not in client.get(path, headers=headers | {"cookie": "a=b"}).headers
    assert allow not in client.post(CLAIM, headers={"origin": "null"}).headers
    assert client.post(CLAIM, headers={"origin": "null"}, json={}).headers[allow] == "*"


def test_origin_guard_limits_real_writes_to_json_handoffs():
    origin = {"origin": "null"}
    for path in (CREATE, CLAIM, "/v1/diagnostics/sessions", "/v1/diagnostics/events"):
        assert client.options(path, headers=origin | {"access-control-request-method": "POST",
            "access-control-request-headers": "content-type"}).headers[allow] == "*"
        # Downstream has no routes, so 404 confirms origin protection passed.
        assert client.post(path, headers=origin, json={}).status_code == 404
        for bad in ({"cookie": "a=b"}, {"authorization": "Bearer test"},
                    {"origin": "https://other.invalid"}, {"content-type": "text/plain"}):
            response = client.post(path, headers=origin | bad, json={})
            assert response.status_code == 403
            assert allow not in response.headers
    for path in ("/v1/excel-auth/handoff/complete", "/v1/excel-auth/handoff/cancel",
                 "/v1/authz/me", "/v1/diagnostics/sessions/claim", "/v1/admin/events", "/other"):
        assert client.post(path, headers=origin, json={}).status_code == 403


def test_management_startup_reads_require_explicit_bearer_and_never_enable_writes():
    base = "/v1/authz/management"
    headers = {"origin": "null", "authorization": "Bearer fixture"}
    for suffix in ("", "/overview", "/locations", "/sections", "/people",
                   "/assignments", "/data-access/catalog"):
        path = base + suffix
        assert client.get(path, headers=headers).headers[allow] == "*"
        assert allow not in client.post(path, headers=headers).headers
        assert allow not in client.options(path, headers={
            "origin": "null", "access-control-request-method": "POST",
            "access-control-request-headers": "authorization,content-type",
        }).headers
    assert allow not in client.get(base + "/assignments/123/profile", headers=headers).headers
