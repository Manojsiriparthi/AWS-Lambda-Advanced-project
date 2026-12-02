"""
Database access for api-query.

Connection path (memorize this):
    Lambda -> RDS Proxy (TLS) -> Aurora reader endpoint

Credentials come from Secrets Manager at connect time - nothing is cached
in code or env vars. The proxy handles pooling and failover reconnects.
"""

import json
import os
import ssl

import boto3
import pg8000.native

# Cached across warm invocations (Lambda container reuse = warm starts).
_secret_cache = None
_secret_arn = os.environ.get("DB_SECRET_ARN", "")
_proxy_host = os.environ.get("DB_PROXY_HOST", "")
_db_name = os.environ.get("DB_NAME", "fraudlens")


def _get_credentials():
    """Fetch DB credentials from Secrets Manager, cached in the container."""
    global _secret_cache
    if _secret_cache is None:
        client = boto3.client("secretsmanager")
        raw = client.get_secret_value(SecretId=_secret_arn)
        _secret_cache = json.loads(raw["SecretString"])
    return _secret_cache


def connection():
    """Open one short-lived TLS connection through the RDS Proxy.

    pg8000 (pure Python) is used because the runtime ships without
    psycopg2 and bundling native wheels per-platform is fragile.
    """
    creds = _get_credentials()

    # TLS required: the cluster enforces rds.force_ssl=1 and the proxy
    # has require_tls. We verify the server but not a custom CA chain
    # (RDS uses regional CAs shipped with the Python trust store).
    return pg8000.native.Connection(
        user=creds["username"],
        password=creds["password"],
        host=_proxy_host,
        port=5432,
        database=_db_name,
        ssl_context=ssl.create_default_context(),
        timeout=5,
    )


def rows_to_dicts(rows, columns):
    """pg8000 returns tuples; give the API plain dicts keyed by column."""
    return [dict(zip(columns, r)) for r in rows]
