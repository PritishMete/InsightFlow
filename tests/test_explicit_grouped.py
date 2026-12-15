import pandas as pd
import pytest

from common.grouped_query import grouped_query


@pytest.fixture
def frame():
    return pd.DataFrame({
        "City": ["A", "A", "A", "B", "B"],
        "Sales": [9, 4, 1, 4, 8], "Days": [1, 8, 7, 6, 8],
        "Units": [8, 2, 5, 2, 7], "Client": ["O'Neil", "Y", "Y", "Z", None],
    })


@pytest.mark.parametrize("condition,expected", [
    ("(Sales > 7 OR Days >= 8) AND Units < 3", {"A": 4}),
    ("Sales > 7 OR (Days >= 8 AND Units < 3)", {"A": 13, "B": 8}),
    ("Sales > 7 OR Days >= 8 AND Units < 3", {"A": 13, "B": 8}),
    ("(Sales > 7 AND Days < 5) OR (Units < 3 AND Days = 6)", {"A": 9, "B": 4}),
    ("Client IN ('O''Neil', 'Z')", {"A": 9, "B": 4}),
    ("(City = 'A' OR City = 'B') AND Days >= 7", {"A": 5, "B": 8}),
])
def test_precedence(frame, condition, expected):
    reply = grouped_query("Total Sales by City where " + condition, frame)
    assert reply["success"]
    assert "O'Neil" not in reply["sql"]
    assert {r["City"]: r["Total Sales"] for r in reply["result"]["rows"]} == expected


def test_top_and_distinct(frame):
    assert grouped_query("Top 1 City by total Sales", frame)["result"]["rows"] == [
        {"City": "A", "Total Sales": 14}]
    assert grouped_query("Count distinct Client by City", frame)["result"]["rows"] == [
        {"City": "A", "Count Distinct Client": 2}, {"City": "B", "Count Distinct Client": 1}]
    assert grouped_query("Make a pivot table", frame) is None


@pytest.mark.parametrize("expr", ["Sales > 7 OR", "(Days > 2", "Days > 2; DROP TABLE data",
                                   "Unknown = 3 OR Units < 9", "Days > 0 OR 1=1",
                                   "Days > 0 AND " * 80 + "Days = 1"])
def test_no_partial_plan(frame, expr):
    assert not grouped_query("Average Sales by City where " + expr, frame)["success"]


@pytest.mark.parametrize("change", [
    {"workspace_id": "other"}, {"working_copy_id": "other"}, {"action": "working_copy.view"},
    {"authorized": False}, {"workspace_authorized": False}, {"source_version": None},
])
def test_copy_decision_must_match_or_reauthorize(monkeypatch, change):
    from dataset_storage import service

    def denied(token):
        raise PermissionError

    monkeypatch.setattr(service, "_claims", denied)
    decision = dict(authorized=True, workspace_authorized=True, workspace_id="w",
                    working_copy_id="c", action="analysis.run", source_dataset_id="d",
                    source_version="v", organization_id="org")
    with pytest.raises(PermissionError):
        service.load_managed_dataset_dataframe(workspace_id="w", token="invalid",
                                               working_copy_id="c", request_decision=decision | change)


def test_count_and_list_use_same_boolean_tree(frame):
    condition = " where (Sales > 7 OR Days >= 8) AND Units < 3"
    assert grouped_query("Count rows" + condition, frame)["result"]["rows"] == [{"Count": 1}]
    rows = grouped_query("Show rows" + condition, frame)["result"]["rows"]
    assert rows == [frame.iloc[1].to_dict()]


def test_router_compatibility():
    from query_router import build_sql_from_plan
    sql = build_sql_from_plan({
        "group_by": ["City"],
        "metrics": [{"column": "Client", "function": "count_distinct"}],
        "filters": [{"column": "Sales", "operator": "greater_than_or_equal", "value": 7},
                    {"column": "City", "operator": "in", "value": ["A", "B"]}],
    }, ["City", "Client", "Sales"])
    assert 'COUNT(DISTINCT "Client")' in sql
    assert '"Sales" >= 7' in sql
    assert """ "City" IN ('A', 'B')""" in sql
