import pandas as pd

from common.data_understanding import profile_dataframe


def test_duplicate_scan_suggests_single_and_composite_keys_without_mutating():
    frame = pd.DataFrame({
        "EmployeeID": ["E1", "E2", "E2"],
        "Phone": ["111", "222", "333"],
        "Department": ["HR", "Sales", "Sales"],
    })
    profile = profile_dataframe(frame)
    options = {item["label"]: item for item in profile["duplicate_key_options"]}
    assert options["EmployeeID"]["duplicate_groups"] == 1
    assert options["EmployeeID"]["recommended"] is False
    assert options["Phone"]["recommended"] is True
    assert any(item["columns"] == ["EmployeeID", "Phone"] and item["recommended"] for item in profile["duplicate_key_options"])
    assert len(frame) == 3


def test_duplicate_key_options_include_null_and_conflict_evidence():
    frame = pd.DataFrame({"id": ["a", "a", None], "email": ["a@x.test", "b@x.test", "c@x.test"]})
    profile = profile_dataframe(frame)
    id_option = next(item for item in profile["duplicate_key_options"] if item["label"] == "id")
    assert id_option["missing_rows"] == 1
    assert id_option["duplicate_rows"] == 2
    assert id_option["recommended"] is False
