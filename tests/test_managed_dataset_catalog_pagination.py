from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone

import core.db
import dataset_storage.service as managed_service


@dataclass
class FakeDataset:
    dataset_id: str
    status: str = "ready"
    dataset_name: str | None = None
    original_filename: str | None = None
    created_at: datetime | None = None


class FakeRepository:
    def __init__(self, datasets):
        self.datasets = datasets
        self.db = self
        self.closed = False

    def list_by_organization(self, organization_id, limit=50, offset=0, location_ids=None):
        # These catalogue unit fixtures model a single authorized branch; the
        # production repository applies location_ids in SQL before pagination.
        return self.datasets[offset : offset + limit]

    def list_versions(self, dataset_id):
        raise AssertionError("no per-item version history query")

    def close(self):
        self.closed = True


def _setup_catalogue(monkeypatch, datasets, *, roles=None, denied_ids=None):
    repo = FakeRepository(datasets)
    monkeypatch.setattr(core.db, "SessionLocal", lambda: repo)
    monkeypatch.setattr(managed_service, "DatasetRepository", lambda _db: repo)
    monkeypatch.setattr(managed_service, "_claims", lambda _token: {"sub": "test-user"})
    monkeypatch.setattr(
        managed_service,
        "_authorization_context",
        lambda _claims, _workspace, *, session: {
            "organization_id": "org-test",
            "role_ids": roles or ["organization_owner"],
        },
    )
    monkeypatch.setattr(
        managed_service, "_recover_stale_processing_uploads", lambda *_args: None
    )

    denied = set(denied_ids or [])

    def page_versions(db, ids):
        assert db is repo.db
        assert denied.isdisjoint(ids)
        assert len(ids) <= 100
        return {}

    monkeypatch.setattr(managed_service, "_page_versions", page_versions)

    def authorize(_claims, _workspace, dataset_id, _action, *, read_context, read_session):
        assert read_context["organization_id"] == "org-test"
        assert read_session is repo.db
        if dataset_id in denied:
            raise managed_service.AuthzError("not authorized")
        return {"location_id": "branch-test", "location_name": "Test Branch"}

    monkeypatch.setattr(managed_service, "_authorize_dataset", authorize)
    monkeypatch.setattr(
        managed_service,
        "_structured_summary",
        lambda dataset, version_count, *, versions: {
            "dataset_id": dataset.dataset_id,
            "dataset_name": dataset.dataset_name or dataset.dataset_id,
            "display_name": dataset.dataset_name or dataset.dataset_id,
            "status": dataset.status,
            "created_at": (
                dataset.created_at.isoformat() if dataset.created_at else None
            ),
            "version_count": version_count,
        },
    )
    return repo


def test_catalogue_paginates_past_first_hundred_authorized_datasets(monkeypatch):
    now = datetime.now(timezone.utc)
    datasets = [
        FakeDataset(
            dataset_id=f"dataset-{index:03d}",
            dataset_name=f"Dataset {index:03d}",
            created_at=now,
        )
        for index in range(251)
    ]
    repo = _setup_catalogue(monkeypatch, datasets)

    first = managed_service.list_authorized_datasets(
        workspace_id="workspace-test", token="test-token", limit=100, offset=0
    )
    last = managed_service.list_authorized_datasets(
        workspace_id="workspace-test", token="test-token", limit=100, offset=200
    )

    assert first["pagination"] == {
        "offset": 0,
        "limit": 100,
        "total": 251,
        "has_more": True,
    }
    assert len(first["datasets"]) == 100
    assert len(last["datasets"]) == 51
    assert last["pagination"]["has_more"] is False
    assert last["datasets"][0]["dataset_id"] == "dataset-200"
    assert last["datasets"][-1]["dataset_id"] == "dataset-250"
    assert repo.closed


def test_catalogue_total_counts_only_authorized_datasets(monkeypatch):
    datasets = [
        FakeDataset(dataset_id=f"dataset-{index}", created_at=datetime.now(timezone.utc))
        for index in range(5)
    ]
    _setup_catalogue(monkeypatch, datasets, denied_ids={"dataset-1", "dataset-3"})

    result = managed_service.list_authorized_datasets(
        workspace_id="workspace-test", token="test-token", limit=100, offset=0
    )

    ids = [item["dataset_id"] for item in result["datasets"]]
    assert ids == ["dataset-0", "dataset-2", "dataset-4"]
    assert result["pagination"]["total"] == 3
    assert result["pagination"]["has_more"] is False


def test_failed_dataset_status_is_visible_only_to_privileged_catalogue(monkeypatch):
    datasets = [
        FakeDataset(dataset_id="ready-dataset", status="ready"),
        FakeDataset(dataset_id="failed-dataset", status="failed"),
    ]
    _setup_catalogue(monkeypatch, datasets, roles=["organization_owner"])

    privileged = managed_service.list_authorized_datasets(
        workspace_id="workspace-test", token="test-token", limit=100, offset=0
    )
    assert [item["status"] for item in privileged["datasets"]] == ["ready", "failed"]

    _setup_catalogue(monkeypatch, datasets, roles=["employee"])
    copy_only = managed_service.list_authorized_datasets(
        workspace_id="workspace-test", token="test-token", limit=100, offset=0
    )
    assert [item["dataset_id"] for item in copy_only["datasets"]] == ["ready-dataset"]



def test_copy_only_catalogue_includes_safe_status_and_branch_metadata(monkeypatch):
    dataset = FakeDataset(
        dataset_id="copy-source",
        status="ready",
        dataset_name="Authorized source",
        created_at=datetime.now(timezone.utc),
    )
    _setup_catalogue(monkeypatch, [dataset], roles=["employee"])

    result = managed_service.list_authorized_datasets(
        workspace_id="workspace-test", token="test-token", limit=100, offset=0
    )

    item = result["datasets"][0]
    assert item["status"] == "ready"
    assert item["location_id"] == "branch-test"
    assert item["location_name"] == "Test Branch"
    assert item["created_at"] == dataset.created_at.isoformat()
    assert "current_version" not in item
    assert "version_count" not in item

def test_read_scope_rechecks_each_resource_and_tombstone(monkeypatch):
    import pytest
    from types import SimpleNamespace

    checked = []
    context = {"organization_id": "org-test", "workspace_id": "ws", "workspace_authorized": True}
    session = SimpleNamespace(get=lambda model, key: SimpleNamespace(
        organization_id="org-test", status="deleted" if key == "gone" else "ready"
    ))

    def authorize(claims, workspace, dataset_id, action, ctx, *, session):
        assert ctx is context
        checked.append((session, dataset_id))
        if dataset_id == "denied":
            raise managed_service.AuthzError("out of scope")
        return {"authorized": True}

    monkeypatch.setattr(managed_service, "_authorize_dataset_in_context", authorize)

    def read(key):
        return managed_service._authorize_dataset(
            {}, "ws", key, "dataset.view_original", read_context=context, read_session=session
        )

    assert read("ok")["authorized"]
    with pytest.raises(managed_service.AuthzError):
        read("denied")
    with pytest.raises(FileNotFoundError):
        read("gone")
    assert checked == [(session, key) for key in ("ok", "denied", "gone")]

def test_authorized_page_loads_current_versions_and_counts_in_one_query():
    from sqlalchemy import create_engine, event
    from sqlalchemy.orm import Session
    from datasets.models import Dataset, DatasetVersion

    engine = create_engine("sqlite://")
    Dataset.__table__.create(engine)
    DatasetVersion.__table__.create(engine)
    with Session(engine) as db:
        for key in ("one", "two", "other"):
            db.add(Dataset(dataset_id=key, organization_id="org", dataset_name=key,
                           schema_hash="x", file_hash="x", source_type="csv",
                           current_version_id="v2"))
        for number in (1, 2):
            db.add(DatasetVersion(dataset_id="one", version_id=f"v{number}",
                                  version_number=number, file_hash="x",
                                  original_filename=f"version{number}.csv"))
        db.commit()
        statements = []
        event.listen(engine, "before_cursor_execute", lambda *args: statements.append(args[2]))
        assert managed_service._page_versions(db, []) == {}
        page = managed_service._page_versions(db, ["one", "two"])
        assert set(page) == {"one", "two"}
        assert page["two"] == (0, [])
        assert page["one"][0] == 2
        assert [v.version_id for v in page["one"][1]] == ["v2"]
        assert len(statements) == 1
    engine.dispose()
