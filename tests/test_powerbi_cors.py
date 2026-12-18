from fastapi import FastAPI
from fastapi.testclient import TestClient
from starlette.middleware.cors import CORSMiddleware
from core.powerbi_cors import PowerBICors, CREATE, CLAIM, READS


app = FastAPI()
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
