"""AWS Lambda entry point for the complete InsightFlow ASGI application."""

from mangum import Mangum

from main import app


from core.db import engine


_asgi = Mangum(app, lifespan="auto")


def handler(event, context):
    try:
        return _asgi(event, context)
    except BaseException:
        # Failed invocations discard idle sockets. Successful requests retain
        # one connection, validated and age-limited by the engine on checkout.
        engine.pool.dispose()
        raise
