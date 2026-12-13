from core.db import _default_sqlite_path


def test_default_sqlite_path_creates_runtime_directory(tmp_path, monkeypatch):
    runtime_dir = tmp_path / "nested" / "runtime"
    monkeypatch.setenv("DATA_ANALYSIS_RUNTIME_DIR", str(runtime_dir))

    db_path = _default_sqlite_path()

    assert db_path == runtime_dir / "enterprise_registry.db"
    assert db_path.parent.exists()


def test_postgres_engine_uses_stale_connection_protection():
    from core import db

    if db.DATABASE_URL.startswith("sqlite"):
        return
    # The production engine is created once at import time; assert the
    # configuration source explicitly so future changes cannot silently drop
    # stale-connection protection for Render/Supabase.
    assert db._engine_pool_options["pool_pre_ping"] is True
    assert db._engine_pool_options["pool_recycle"] == 600


def test_startup_reuses_one_connection_and_adds_only_nullable_columns(monkeypatch):
    from types import SimpleNamespace
    from sqlalchemy import Column, Integer, MetaData, Table, create_engine, event
    from core import db

    engine = create_engine("sqlite://")
    metadata = MetaData()
    Table("existing", metadata, Column("id", Integer, primary_key=True),
          Column("extra", Integer), Column("required_later", Integer, nullable=False))
    Table("new_table", metadata, Column("id", Integer, primary_key=True))
    with engine.begin() as conn:
        conn.exec_driver_sql("CREATE TABLE existing (id INTEGER PRIMARY KEY)")
        conn.exec_driver_sql("INSERT INTO existing VALUES (7)")
    monkeypatch.setattr(db, "engine", engine)
    monkeypatch.setattr(db, "Base", SimpleNamespace(metadata=metadata))
    checkouts = []
    event.listen(engine, "checkout", lambda *_: checkouts.append(1))
    db.init_db()
    db.init_db()
    assert len(checkouts) == 2
    with engine.connect() as conn:
        assert db.table_columns(conn, {"existing", "new_table", "absent"}) == {
            "existing": {"id", "extra"}, "new_table": {"id"},
        }
        assert conn.exec_driver_sql("SELECT id FROM existing").scalar_one() == 7
    engine.dispose()


def test_postgres_readiness_batches_and_rejects_partial_metadata(monkeypatch):
    from unittest.mock import MagicMock
    import pytest
    import main

    engine = MagicMock()
    engine.dialect.name = "postgresql"
    monkeypatch.setattr(main, "engine", engine)
    reflected = []

    def metadata(conn, names):
        assert conn is engine.connect.return_value.__enter__.return_value
        values = {name: set(main._REQUIRED_AUTHZ_COLUMNS.get(name, {"id"})) for name in names}
        reflected.append(values)
        if len(reflected) == 2:
            del values["principals"]
        if len(reflected) == 3:
            values["diagnostic_events"].remove("payload")
        return values

    monkeypatch.setattr(main, "table_columns", metadata)
    main._verify_required_schema()
    for _ in range(2):
        with pytest.raises(RuntimeError, match="schema is incomplete"):
            main._verify_required_schema()
    assert engine.connect.call_count == len(reflected) == 3
