"""AWS Lambda entry point for the complete InsightFlow ASGI application."""

from mangum import Mangum

from main import app


from core.db import engine


_asgi = Mangum(app, lifespan="auto")


def handler(event, context):
    try:
        return _asgi(event, context)
    finally:
        # End all reuse here, including for failed requests.
        engine.pool.dispose()
