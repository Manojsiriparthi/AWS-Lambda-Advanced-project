"""
Database access for api-action.

Same connection pattern as api-query: credentials from Secrets Manager,
TLS through the RDS Proxy. This module is intentionally identical so both
Lambdas behave the same way against the database.
"""

import json
import os
import ssl

import boto3
import pg8000.native

_secret_cache = None
_secret_arn   = os.environ.get("DB_SECRET_ARN", "")
_proxy_host   = os.environ.get("DB_PROXY_HOST", "")
_db_name      = os.environ.get("DB_NAME", "fraudlens")


def _get_credentials():
    global _secret_cache
    if _secret_cache is None:
        client = boto3.client("secretsmanager")
        raw = client.get_secret_value(SecretId=_secret_arn)
        _secret_cache = json.loads(raw["SecretString"])
    return _secret_cache


def connection():
    creds = _get_credentials()
    return pg8000.native.Connection(
        user=creds["username"],
        password=creds["password"],
        host=_proxy_host,
        port=5432,
        database=_db_name,
        ssl_context=ssl.create_default_context(),
        timeout=5,
    )
