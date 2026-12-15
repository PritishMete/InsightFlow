import asyncio
import json

import httpx
import pytest
from fastapi.testclient import TestClient

import main


def test_nim_filter_keeps_columns_private(monkeypatch):
    import command_agent
    monkeypatch.setenv("NVIDIA_API_KEY", "synthetic-test")
    monkeypatch.setenv("NVIDIA_MODEL", "nvidia/test")
    monkeypatch.setattr(command_agent, "strict_enabled", lambda: True)
    calls = []

    async def send(self, request, **kwargs):
        calls.append(request)
        plan = {"intent": "filter", "logic": "AND", "filters": [
            {"column": "FIELD_01", "operator": "greater_than", "value": 42}
        ]}
        return httpx.Response(200, request=request, json={
            "choices": [{"message": {"content": json.dumps(plan)}}]
        })

    monkeypatch.setattr(httpx.AsyncClient, "send", send)
    result = asyncio.run(command_agent.parse_filter_plan("Show Revenue above 42", ["Revenue"]))
    assert result["planner"].startswith("nim")
    assert result["filters"][0]["column"] == "Revenue"
    assert len(calls) == 1
    assert str(calls[0].url) == "https://integrate.api.nvidia.com/v1/chat/completions"
    payload = json.loads(calls[0].content)
    assert payload["model"] == "nvidia/test"
    assert "Revenue" not in json.dumps(payload)


def test_smart_query_preserves_client_contract(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_LAMBDA_ANALYSIS_URL", "INSIGHTFLOW_LAMBDA_ANALYSIS_URL")

    async def route(text, df, sheets):
        return {"route": "sql", "success": True, "result": {"rows": [[int(df["Amount"].sum())]]}}

    monkeypatch.setattr(main, "handle_smart_query", route)
    monkeypatch.setattr(main, "_queue_learning_event", lambda **kwargs: None)
    response = TestClient(main.app).post("/smart_query", data={"text": "Total Amount"},
        files={"file": ("sample.csv", b"Amount\n3\n5\n", "text/csv")})
    assert response.json()["route"] == "sql"
    assert response.json()["result"]["rows"] == [[8]]


def test_missing_key_never_falls_back_to_google(monkeypatch):
    from common.nvidia_nim import complete
    monkeypatch.delenv("NVIDIA_API_KEY", raising=False)
    monkeypatch.setenv("GOOGLE_API_KEY", "unused")
    with pytest.raises(RuntimeError, match="NVIDIA_API_KEY"):
        asyncio.run(complete("Synthetic input"))


@pytest.mark.parametrize("endpoint", ["filter", "command"])
def test_local_planner_authorization(monkeypatch, endpoint):
    from firebase_authz import middleware, supabase_provider

    calls = []
    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setattr(middleware, "verify_supabase_access_token",
                        lambda *a, **kw: {"uid": "test", "email_verified": True})

    def authorize(claims, workspace, action, resource):
        calls.append((workspace, action, resource))
        return {}

    async def fake_plan(*args):
        return {"action": "unknown", "intent": "filter", "planner": "nim"}

    monkeypatch.setattr(supabase_provider, "authorize", authorize)
    monkeypatch.setattr(main, "parse_filter_plan", fake_plan)
    monkeypatch.setattr(main, "parse_agentic_command", fake_plan)
    client = TestClient(main.app)
    path = "/v1/local-planner/" + endpoint
    headers = {"Authorization": "Bearer synthetic", "X-InsightFlow-Workspace-ID": "workspace"}
    data = {"text": "filter Amount", "available_columns": ["Amount"]}
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace: {
        "workspace_authorized": True, "role_ids": [role],
    })
    role = "employee"
    assert client.post(path, json=data).status_code == 401
    assert client.post(path, headers=headers, json=data).status_code == 403
    role = "organization_owner"
    calls.clear()
    response = client.post(path, headers=headers, json=data)
    assert response.status_code == 200
    assert calls[0] == ("workspace", "analysis.run", None)
    assert client.post(path, headers=headers, json={**data, "rows": [[1]]}).status_code == 400
    assert client.post(path, headers=headers, json={**data, "dataset_id": "other"}).status_code == 400
    assert client.post("/agentic_filter_plan", headers=headers, json=data).status_code == 403


def test_nim_or_and_token_metadata(monkeypatch, caplog):
    import command_agent
    monkeypatch.setenv("NVIDIA_API_KEY", "synthetic-test")
    monkeypatch.setattr(command_agent, "strict_enabled", lambda: True)
    caplog.set_level("INFO", logger="common.nvidia_nim")

    async def send(self, request, **kwargs):
        plan = {"intent": "filter", "logic": "OR", "filters": [
            {"column": "FIELD_01", "operator": "greater_than", "value": 850},
            {"column": "FIELD_02", "operator": "equals", "value": 1},
        ]}
        return httpx.Response(200, request=request, json={
            "choices": [{"message": {"content": json.dumps(plan)}}],
            "usage": {"prompt_tokens": 17, "completion_tokens": 23, "total_tokens": 40},
        })

    monkeypatch.setattr(httpx.AsyncClient, "send", send)
    result = asyncio.run(command_agent.parse_filter_plan(
        "Show rows where Revenue exceeds 850 or Units equal 1", ["Revenue", "Units"]))
    assert result["logic"] == "OR"
    assert len(result["filters"]) == 2
    assert "latency_ms=" in caplog.text
    assert "'total_tokens': 40" in caplog.text
