# core/db.py
# ─────────────────────────────────────────────────────────────────────────────
# Shared SQLAlchemy engine/session/Base for every NEW backend feature
# (dataset registry, schema intelligence, query history, and anything added
# after them). Nothing in the existing codebase (main.py, cleaning_agent.py,
# query_router.py, data_cleaner.py, ai_engine.py, ...) is touched by this —
# it's a brand-new, independent persistence layer that those modules don't
# need to know exists.
#
# DATABASE_URL:
#   - Not set                -> local SQLite file `enterprise_registry.db`
#     in the working directory. Fine for local dev; do NOT rely on this in
#     production on Render, since its filesystem is ephemeral across deploys
#     (ai_engine.py's own comment about /tmp being cleared already flags
#     this same constraint for the intent model).
#   - Set (e.g. to a managed Postgres URL from Render/Neon/Supabase)
#     -> used as-is. This is what real deployments should do; the registry
#     is meant to persist indefinitely, unlike the /tmp-based intent model.
#
# Every feature package imports `Base` from here and defines its models
# against it, so `init_db()` (called once, at process startup) creates
# every table in one place without any package needing to import another
# package's models directly.
# ─────────────────────────────────────────────────────────────────────────────

import os
from pathlib import Path

from sqlalchemy import bindparam, create_engine, inspect, text
from sqlalchemy.orm import DeclarativeBase, sessionmaker


def _default_sqlite_path() -> Path:
    runtime_root = Path(os.environ.get("DATA_ANALYSIS_RUNTIME_DIR", Path(__file__).resolve().parents[1] / "runtime"))
    runtime_root.mkdir(parents=True, exist_ok=True)
    return runtime_root / "enterprise_registry.db"


def _database_url() -> str:
    override = os.environ.get("DATABASE_URL")
    if override:
        return override
    if os.environ.get("RENDER") or os.environ.get("RENDER_SERVICE_ID"):
        raise RuntimeError("DATABASE_URL is required when running on Render.")
    return f"sqlite:///{_default_sqlite_path().as_posix()}"


DATABASE_URL = _database_url()

# Bound PostgreSQL connection establishment so a database/network outage
# cannot hold the ASGI startup lifecycle until Render's port-scan timeout.
_connect_args = (
    {"check_same_thread": False}
    if DATABASE_URL.startswith("sqlite")
    else {"connect_timeout": 10}
)

_engine_pool_options = {}
if os.environ.get("AWS_LAMBDA_FUNCTION_NAME") and DATABASE_URL.startswith("postgresql"):
    # Keep one warm connection; validate on every checkout after Lambda freeze.
    # Recycle after a minute rather than reconnecting on every request.
    from sqlalchemy.engine import make_url

    _engine_pool_options.update(pool_size=1, max_overflow=-1,
                                pool_pre_ping=True, pool_recycle=60)
    if make_url(DATABASE_URL).get_dialect().driver == "psycopg":
        _connect_args["prepare_threshold"] = None
elif not DATABASE_URL.startswith("sqlite"):
    # Render/Supabase/Postgres connections can be dropped while the service is
    # idle. Validate a pooled connection before checkout and recycle older
    # connections so ManagementShell never inherits a dead idle socket.
    _engine_pool_options.update(pool_pre_ping=True, pool_recycle=600)

engine = create_engine(
    DATABASE_URL,
    connect_args=_connect_args,
    future=True,
    **_engine_pool_options,
)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)


class Base(DeclarativeBase):
    """Shared declarative base. Every new feature's models.py subclasses this
    (never a package-local Base), so init_db() below sees every table."""
    pass


def get_db():
    """FastAPI dependency — yields a request-scoped Session, always closed
    afterward even if the request raises. Use as:

        @router.post("/x")
        def endpoint(db: Session = Depends(get_db)): ...
    """
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def init_db(*, extra_tables=()):
    """Creates every table registered on `Base.metadata`. Call ONCE at app
    startup (see INTEGRATION.md) — safe to call repeatedly, it's a no-op for
    tables that already exist. Must run AFTER all feature models.py modules
    have been imported at least once (importing the routers below already
    guarantees this, since each router module imports its own models).
    """
    # Import every feature's models so their tables register on Base.metadata
    # before create_all runs. Deliberately done here rather than at module
    # top-level to avoid import-order/circular-import surprises.
    from datasets import models as _dataset_models          # noqa: F401
    from schema_intelligence import models as _schema_models  # noqa: F401
    from query_history import models as _history_models       # noqa: F401
    from plan_cache import models as _plan_cache_models        # noqa: F401

    # NullPool closes the physical connection after each checkout. Bind the
    # entire startup check to one transaction, including any required DDL.
    # Additional names are read only and never added to Base.metadata.
    with engine.begin() as conn:
        names = {table.name for table in Base.metadata.sorted_tables}
        requested = names.union(extra_tables)
        existing = table_columns(conn, requested)
        if names.difference(existing):
            Base.metadata.create_all(bind=conn)
            existing = table_columns(conn, requested)
        _add_missing_columns(conn, existing)
        return existing


def table_columns(conn, names):
    """Reflect only requested default-schema tables, in a single batch."""
    if not names:
        return {}
    if conn.dialect.name == "postgresql":
        # Only names are needed. Full type reflection also fetches domains,
        # enum metadata and defaults over the network on every new instance.
        statement = text("""
            SELECT c.relname, a.attname
            FROM pg_catalog.pg_class AS c
            JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
            JOIN pg_catalog.pg_attribute AS a ON a.attrelid = c.oid
            WHERE c.relname IN :names AND c.relkind IN ('r', 'p', 'f')
              AND pg_catalog.pg_table_is_visible(c.oid)
              AND n.nspname <> 'pg_catalog' AND c.relpersistence <> 't'
              AND a.attnum > 0 AND NOT a.attisdropped
        """).bindparams(bindparam("names", expanding=True))
        observed = {}
        for table, column in conn.execute(statement, {"names": sorted(names)}):
            observed.setdefault(table, set()).add(column)
        return observed
    columns = inspect(conn).get_multi_columns(filter_names=sorted(names))
    return {
        table: {column["name"] for column in fields}
        for (schema, table), fields in columns.items()
        if schema is None and table in names
    }


def _add_missing_columns(conn, existing) -> None:
    """`create_all` (above) only CREATES tables that don't exist yet — it
    never ALTERs a table that's already there, so a column added to a
    models.py after a database has already been deployed (e.g.
    `query_history.planner_version`) would silently never show up on an
    existing Render/Postgres/on-disk-SQLite database. This project has no
    Alembic (or other) migration tooling, so this is the minimal, additive
    substitute: for every table already on Base.metadata, add any column
    that's declared on the model but missing from the live table, as a
    NULLable ADD COLUMN. Nullable-only is deliberate — that's the only kind
    of ALTER that's always safe to run against a table that may already
    have rows, on both SQLite and Postgres, with zero risk to existing data
    or existing queries. Safe to call on every startup: columns that
    already exist are simply skipped.
    """
    for table in Base.metadata.sorted_tables:
        if table.name not in existing:
            raise RuntimeError("A required application table was not created.")
        existing_columns = existing[table.name]
        for column in table.columns:
            if column.name in existing_columns:
                continue
            if not column.nullable:
                # Not safe to auto-add a NOT NULL column to a table that may
                # already have rows — skip; this should be a real migration.
                continue
            ddl_type = column.type.compile(dialect=engine.dialect)
            conn.execute(text(f'ALTER TABLE {table.name} ADD COLUMN "{column.name}" {ddl_type}'))
            existing_columns.add(column.name)
