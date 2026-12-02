"""Database access for trainer — same connection pattern."""
import json, os, ssl, boto3, pg8000.native

_secret_cache = None

def _creds():
    global _secret_cache
    if _secret_cache is None:
        raw = boto3.client("secretsmanager").get_secret_value(
            SecretId=os.environ["DB_SECRET_ARN"]
        )
        _secret_cache = json.loads(raw["SecretString"])
    return _secret_cache

def connection():
    c = _creds()
    return pg8000.native.Connection(
        user=c["username"], password=c["password"],
        host=os.environ["DB_PROXY_HOST"], port=5432,
        database=os.environ.get("DB_NAME", "fraudlens"),
        ssl_context=ssl.create_default_context(), timeout=5,
    )
