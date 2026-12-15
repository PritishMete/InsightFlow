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
