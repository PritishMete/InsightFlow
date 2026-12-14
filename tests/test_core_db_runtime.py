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


def test_lambda_startup_one_checkout_and_one_catalog_query(monkeypatch):
    from unittest.mock import MagicMock
    from sqlalchemy.dialects import postgresql
    import pytest
    import main
    from core import db
    from security_hardening import DatabaseRateLimiter

    engine = MagicMock()
    conn = engine.begin.return_value.__enter__.return_value
    engine.dialect = conn.dialect = postgresql.dialect()
    monkeypatch.setenv("AWS_LAMBDA_FUNCTION_NAME", "startup-test")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setenv("DATABASE_URL", "postgresql://isolated")
    monkeypatch.setattr(db, "engine", engine)
    monkeypatch.setattr(main, "engine", engine)
    monkeypatch.setattr(main, "_PRODUCTION_READY", False)
    monkeypatch.setattr(main, "_rate_limiter", DatabaseRateLimiter(engine))
    columns = {t.name: set(t.columns.keys()) for t in db.Base.metadata.sorted_tables}
    for name in main._AUTHZ_TABLES:
        columns.setdefault(name, set()).update(main._REQUIRED_AUTHZ_COLUMNS.get(name, {"id"}))
    columns["api_rate_limit_buckets"] = {"bucket_key", "window_start", "request_count"}

    def catalog(query, params):
        sql = str(query.compile(dialect=conn.dialect))
        assert "pg_catalog.pg_table_is_visible" in sql and "NOT a.attisdropped" in sql
        assert main._AUTHZ_TABLES.issubset(params["names"])
        assert "api_rate_limit_buckets" in params["names"]
        return [(t, col) for t in params["names"] for col in columns[t]]

    conn.execute.side_effect = catalog
    main._initialize_production_database()
    assert main._PRODUCTION_READY and main._rate_limiter._initialized
    assert engine.begin.call_count == conn.execute.call_count == 1
    engine.connect.assert_not_called()

    columns["diagnostic_events"].remove("payload")
    with pytest.raises(RuntimeError, match="authorization database schema is incomplete"):
        main._initialize_production_database()
    assert not main._PRODUCTION_READY
    columns["diagnostic_events"].add("payload")
    columns["api_rate_limit_buckets"].remove("request_count")
    with pytest.raises(RuntimeError, match="rate limiter schema is incomplete"):
        main._initialize_production_database()
    assert not main._PRODUCTION_READY


def test_missing_rate_limit_table_keeps_creation_path():
    from unittest.mock import MagicMock
    from security_hardening import DatabaseRateLimiter

    engine = MagicMock()
    limiter = DatabaseRateLimiter(engine)
    limiter.initialize(observed={})
    assert limiter._initialized
    engine.begin.return_value.__enter__.return_value.execute.assert_called_once()
