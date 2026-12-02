"""
FraudLens api-action Lambda (sync, admin-only writes).

Routes:
    POST /transactions/{id}/decision  approve or reject a PENDING transaction
    POST /inject                      upload one file per transaction to S3
                                      (Option A: S3 -> SQS -> tx-processor)
    OPTIONS /...                      CORS preflight

SECURITY: two independent auth checks on every mutation:
    1. API Gateway JWT authorizer validates the access token.
    2. This handler checks cognito:groups contains fraudlens-admins.
"""

import json
import logging
import os
import random as _rnd
import time
import uuid

import boto3

import db

log = logging.getLogger()
log.setLevel(logging.INFO)

ALLOWED_ORIGIN = os.environ.get("ALLOWED_ORIGIN", "*")
ADMIN_GROUP    = "fraudlens-admins"
DATA_BUCKET    = os.environ["DATA_BUCKET"]

s3 = boto3.client("s3")

# ---------------------------------------------------------------------------
# Response helpers
# ---------------------------------------------------------------------------

def _resp(status, body):
    return {
        "statusCode": status,
        "headers": {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
            "Access-Control-Allow-Methods": "POST,OPTIONS",
            "Access-Control-Allow-Headers": "Authorization,Content-Type",
        },
        "body": json.dumps(body, default=str),
    }

ok          = lambda b: _resp(200, b)
forbidden   = lambda m="Admin access required": _resp(403, {"error": m})
bad_request = lambda m: _resp(400, {"error": m})
not_found   = lambda m="Not found": _resp(404, {"error": m})

def options_response():
    return {"statusCode": 204, "headers": {
        "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
        "Access-Control-Allow-Methods": "POST,OPTIONS",
        "Access-Control-Allow-Headers": "Authorization,Content-Type",
    }}

# ---------------------------------------------------------------------------
# Admin guard - second independent check after the JWT authorizer
# ---------------------------------------------------------------------------

def assert_admin(event):
    """Return admin email or raise PermissionError."""
    claims = (
        event.get("requestContext", {})
             .get("authorizer", {})
             .get("jwt", {})
             .get("claims", {})
    )
    if not isinstance(claims, dict):
        claims = {}
    groups = claims.get("cognito:groups", "")
    if isinstance(groups, str):
        group_names = [group.strip() for group in groups.split(",")]
    elif isinstance(groups, list):
        group_names = [group for group in groups if isinstance(group, str)]
    else:
        group_names = []
    if ADMIN_GROUP not in group_names:
        raise PermissionError("caller is not in fraudlens-admins")
    return claims.get("email") or claims.get("cognito:username", "unknown-admin")

# ---------------------------------------------------------------------------
# Route: POST /transactions/{id}/decision
# ---------------------------------------------------------------------------

def decision(event):
    """Approve or reject a PENDING transaction and write an audit row."""
    try:
        actor = assert_admin(event)
    except PermissionError as exc:
        return forbidden(str(exc))

    txn_id = (event.get("pathParameters") or {}).get("id", "")
    if not txn_id:
        return bad_request("missing transaction id")

    try:
        body = json.loads(event.get("body") or "{}")
    except (TypeError, json.JSONDecodeError):
        return bad_request("invalid JSON body")

    if not isinstance(body, dict):
        return bad_request("JSON body must be an object")

    action = body.get("action", "")
    if not isinstance(action, str):
        return bad_request("action must be APPROVED or REJECTED")
    action = action.upper()
    if action not in ("APPROVED", "REJECTED"):
        return bad_request("action must be APPROVED or REJECTED")

    con = db.connection()
    try:
        rows = con.run(
            "SELECT status FROM transactions WHERE transaction_id = :i",
            i=txn_id,
        )
        if not rows:
            return not_found("transaction not found")

        previous = rows[0][0]
        if previous != "PENDING":
            return bad_request(
                f"transaction is {previous} - only PENDING can be acted on"
            )

        con.run(
            """
            UPDATE transactions
            SET status       = :s,
                processed_at = now(),
                ai_reason    = :r
            WHERE transaction_id = :i
            """,
            s=action,
            r=f"Manual {action.lower()} by admin {actor}",
            i=txn_id,
        )

        con.run(
            """
            INSERT INTO decision_history
                (transaction_id, previous_status, new_status, actor, reason)
            VALUES (:tid, :prev, :new, :actor, :reason)
            """,
            tid=txn_id,
            prev=previous,
            new=action,
            actor=actor,
            reason="Manual override via admin UI",
        )
    finally:
        con.close()

    log.info(json.dumps({
        "event": "decision",
        "transaction_id": txn_id,
        "action": action,
        "actor": actor,
    }))

    return ok({"transaction_id": txn_id, "status": action})

# ---------------------------------------------------------------------------
# Route: POST /inject  (Option A: one file per transaction)
# ---------------------------------------------------------------------------

_FIRST  = ["Aarav","Priya","Rahul","Sneha","Vikram","Ananya","Karan","Meera","Rohit","Divya"]
_LAST   = ["Sharma","Patel","Reddy","Nair","Iyer","Gupta","Singh","Rao","Mehta","Bose"]
_MERCH  = ["Amazon","Flipkart","Uber","Swiggy","IRCTC","Apple","Myntra","BigBasket"]
_CATS   = ["Electronics","Travel","Food","Groceries","Gaming","Fashion"]


def _make_transaction():
    return {
        "transaction_id": f"TXN-{uuid.uuid4().hex[:10].upper()}",
        "customer_id":    f"CUS-{_rnd.randint(1000, 9999)}",
        "first_name":     _rnd.choice(_FIRST),
        "last_name":      _rnd.choice(_LAST),
        "amount":         round(20 + _rnd.random() * 4800, 2),
        "currency":       "INR",
        "merchant":       _rnd.choice(_MERCH),
        "category":       _rnd.choice(_CATS),
        "channel":        "online" if _rnd.random() < 0.7 else "pos",
    }


def inject(event):
    """Write one S3 object per transaction.

    Pipeline (Option A):
        S3 object created -> S3 event notification -> SQS message
                          -> tx-processor Lambda (one invocation per txn)

    Each transaction gets its own retry budget and DLQ slot.
    """
    try:
        actor = assert_admin(event)
    except PermissionError as exc:
        return forbidden(str(exc))

    try:
        body = json.loads(event.get("body") or "{}")
    except (TypeError, json.JSONDecodeError):
        return bad_request("invalid JSON body")

    if not isinstance(body, dict):
        return bad_request("JSON body must be an object")

    batch_size = body.get("batch_size", 100)
    if isinstance(batch_size, bool) or not isinstance(batch_size, int):
        return bad_request("batch_size must be an integer")
    if not 1 <= batch_size <= 100:
        return bad_request("batch_size must be between 1 and 100")

    for _ in range(batch_size):
        txn = _make_transaction()
        s3.put_object(
            Bucket=DATA_BUCKET,
            Key=f"raw-transactions/{txn['transaction_id']}.json",
            Body=json.dumps({"transaction": txn}),
            ContentType="application/json",
        )

    log.info(json.dumps({"event": "inject", "batch_size": batch_size, "actor": actor}))
    return ok({"injected": batch_size})

# ---------------------------------------------------------------------------
# Router
# ---------------------------------------------------------------------------

ROUTES = {
    ("POST",    "/transactions/{id}/decision"): decision,
    ("POST",    "/inject"):                     inject,
    ("OPTIONS", "/transactions/{id}/decision"): lambda _: options_response(),
    ("OPTIONS", "/inject"):                     lambda _: options_response(),
}


def _match(pattern, path):
    """One-segment wildcard: /transactions/{id}/decision vs actual path."""
    pp = pattern.rstrip("/").split("/")
    ap = path.rstrip("/").split("/")
    if len(pp) != len(ap):
        return False
    return all(p == a or p.startswith("{") for p, a in zip(pp, ap))


def handler(event, context):
    started = time.time()
    path    = event.get("rawPath", "/").rstrip("/") or "/"
    if path.startswith("/api/"):
        path = path[len("/api"):]
    elif path == "/api":
        path = "/"

    method = (
        event.get("requestContext", {}).get("http", {}).get("method", "POST")
    )

    fn = ROUTES.get((method, path))
    if fn is None:
        for (m, pat), func in ROUTES.items():
            if m == method and _match(pat, path):
                if "{id}" in pat:
                    path_parameters = event.get("pathParameters")
                    if not isinstance(path_parameters, dict):
                        path_parameters = {}
                        event["pathParameters"] = path_parameters
                    path_parameters.setdefault(
                        "id", path.split("/")[-2]
                        if path.endswith("/decision")
                        else path.split("/")[-1]
                    )
                fn = func
                break

    if fn is None:
        return _resp(404, {"error": f"no route for {method} {path}"})

    try:
        log.info(json.dumps({
            "route": f"{method} {path}",
            "request_id": event.get("requestContext", {}).get("requestId"),
        }))
        return fn(event)
    except Exception:
        log.exception("handler error")
        return _resp(500, {"error": "internal error"})
    finally:
        log.info(json.dumps({
            "route": f"{method} {path}",
            "duration_ms": round((time.time() - started) * 1000),
        }))
