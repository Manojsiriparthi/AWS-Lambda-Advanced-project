"""
FraudLens api-query Lambda (sync, behind API Gateway).

Serves the frontend read path:
    GET  /transactions          list + status filter + pagination
    GET  /transactions/{id}     full detail + AI panel + similar (pgvector)
    GET  /stats                 dashboard aggregates + daily volume
    OPTIONS /...                CORS preflight (unauthenticated at the edge)
    GET  /health                liveness probe (no DB touch)

Auth note: every data route arrives already validated by the Cognito JWT
authorizer at API Gateway - this handler trusts the gateway. Admin
mutations live in api-action (separate function, later phase).
"""

import json
import logging
import os
import time

import db

log = logging.getLogger()
log.setLevel(logging.INFO)

ALLOWED_ORIGINS = os.environ.get("ALLOWED_ORIGINS", "*")

# Route table: path -> method -> handler function (populated at bottom).
routes = {}


# ---------------------------------------------------------------------------
# Response helpers - uniform shape for every route, CORS on everything.
# ---------------------------------------------------------------------------

def response(status, body):
    return {
        "statusCode": status,
        "headers": {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": ALLOWED_ORIGINS,
            "Access-Control-Allow-Methods": "GET,OPTIONS",
            "Access-Control-Allow-Headers": "Authorization,Content-Type",
        },
        "body": json.dumps(body, default=str),
    }


def ok(body):
    return response(200, body)


def not_found(msg="Not found"):
    return response(404, {"error": msg})


def bad_request(msg):
    return response(400, {"error": msg})


# ---------------------------------------------------------------------------
# Handlers
# ---------------------------------------------------------------------------

def health(_event):
    """Liveness: no auth, no DB - proves the wiring, costs nothing."""
    return ok({"status": "healthy"})


def options(_event):
    """CORS preflight: browsers cannot send the JWT on OPTIONS, and the
    gateway authorizes these routes as NONE, so we just confirm."""
    return {"statusCode": 204, "headers": {
        "Access-Control-Allow-Origin": ALLOWED_ORIGINS,
        "Access-Control-Allow-Methods": "GET,OPTIONS",
        "Access-Control-Allow-Headers": "Authorization,Content-Type",
    }}


def list_transactions(event):
    """GET /transactions?status=&page=&page_size=

    Reads go to the proxy -> reader endpoint. WHERE depends on an
    allow-listed status value only (never raw SQL interpolation).
    """
    params = event.get("queryStringParameters") or {}

    status = params.get("status", "").upper()
    if status and status not in ("APPROVED", "PENDING", "REJECTED"):
        return bad_request("status must be APPROVED, PENDING or REJECTED")

    try:
        page = max(1, int(params.get("page", 1)))
        page_size = min(100, max(1, int(params.get("page_size", 25))))
    except ValueError:
        return bad_request("page and page_size must be integers")
    offset = (page - 1) * page_size

    con = db.connection()
    try:
        if status:
            total = con.run(
                "SELECT COUNT(*) FROM transactions WHERE status = :s",
                s=status,
            )[0][0]
            rows = con.run(
                """
                SELECT transaction_id, first_name, last_name, customer_id,
                       amount, currency, merchant, category, channel,
                       status, risk_score, ai_model, created_at
                FROM transactions
                WHERE status = :s
                ORDER BY created_at DESC
                LIMIT :limit OFFSET :offset
                """,
                s=status, limit=page_size, offset=offset,
            )
        else:
            total = con.run("SELECT COUNT(*) FROM transactions")[0][0]
            rows = con.run(
                """
                SELECT transaction_id, first_name, last_name, customer_id,
                       amount, currency, merchant, category, channel,
                       status, risk_score, ai_model, created_at
                FROM transactions
                ORDER BY created_at DESC
                LIMIT :limit OFFSET :offset
                """,
                limit=page_size, offset=offset,
            )
        cols = [c["name"] for c in con.columns] if rows else []
        items = db.rows_to_dicts(rows, cols)
    finally:
        con.close()

    return ok({"items": items, "total": total, "page": page})


def get_transaction(event):
    """GET /transactions/{id} - full row + AI reason + pgvector neighbours."""
    txn_id = (event.get("pathParameters") or {}).get("id", "")
    if not txn_id:
        return bad_request("missing transaction id")

    con = db.connection()
    try:
        rows = con.run(
            """
            SELECT transaction_id, first_name, last_name, customer_id,
                   amount, currency, merchant, category, channel,
                   status, risk_score, ai_reason, ai_model, raw_s3_key,
                   created_at, processed_at
            FROM transactions
            WHERE transaction_id = :i
            """,
            i=txn_id,
        )
        if not rows:
            return not_found("transaction not found")

        cols = [c["name"] for c in con.columns]
        txn = db.rows_to_dicts(rows, cols)[0]

        # pgvector similarity: cosine distance (<=>) to the 3 nearest
        # transactions that have embeddings. NULL embeddings simply do not
        # participate (WHERE clause below).
        similar = []
        sim_rows = con.run(
            """
            SELECT t2.transaction_id, t2.first_name, t2.last_name,
                   t2.merchant, t2.status,
                   1 - (t2.embedding <=> t1.embedding) AS similarity
            FROM transactions t1, transactions t2
            WHERE t1.transaction_id = :i
              AND t2.transaction_id <> :i
              AND t2.embedding IS NOT NULL
              AND t1.embedding IS NOT NULL
            ORDER BY t2.embedding <=> t1.embedding
            LIMIT 3
            """,
            i=txn_id,
        )
        sim_cols = [c["name"] for c in con.columns]
        similar = db.rows_to_dicts(sim_rows, sim_cols)
    finally:
        con.close()

    # The embedding itself is never sent to the browser (huge + useless
    # there); the SELECT above simply did not request it.
    txn.pop("embedding", None)
    return ok({"transaction": txn, "similar_transactions": similar})


def stats(_event):
    """GET /stats - KPI aggregates + daily volume, one round trip."""
    con = db.connection()
    try:
        totals = con.run(
            """
            SELECT COUNT(*) AS total,
                   COUNT(*) FILTER (WHERE status = 'APPROVED') AS approved,
                   COUNT(*) FILTER (WHERE status = 'PENDING')  AS pending,
                   COUNT(*) FILTER (WHERE status = 'REJECTED') AS rejected,
                   COALESCE(AVG(risk_score), 0)               AS avg_risk
            FROM transactions
            """
        )[0]
        volume = con.run(
            """
            SELECT to_char(date_trunc('day', created_at), 'DD Mon') AS day,
                   COUNT(*) FILTER (WHERE status = 'APPROVED') AS approved,
                   COUNT(*) FILTER (WHERE status = 'PENDING')  AS pending,
                   COUNT(*) FILTER (WHERE status = 'REJECTED')  AS rejected
            FROM transactions
            WHERE created_at > now() - interval '7 days'
            GROUP BY 1, date_trunc('day', created_at)
            ORDER BY date_trunc('day', created_at)
            """
        )
    finally:
        con.close()

    vcols = ["day", "approved", "pending", "rejected"]
    return ok({
        "total": totals[0],
        "approved": totals[1],
        "pending": totals[2],
        "rejected": totals[3],
        "avg_risk": float(totals[4]),
        "volume_by_day": db.rows_to_dicts(volume, vcols),
    })


# ---------------------------------------------------------------------------
# Router
# ---------------------------------------------------------------------------

def _register(path, method, fn):
    routes[(path, method)] = fn

_register("/transactions", "GET", list_transactions)
_register("/transactions/{id}", "GET", get_transaction)
_register("/stats", "GET", stats)
_register("/health", "GET", health)

for p in ["/transactions", "/transactions/{id}", "/stats", "/inject"]:
    _register(p, "OPTIONS", options)


def handler(event, context):
    """API Gateway v2 HTTP API event shape."""
    started = time.time()
    path = event.get("rawPath", "").rstrip("/") or "/"

    # CloudFront may forward an /api base path; internal routes never
    # carry it, so strip a single leading /api if present.
    if path.startswith("/api/"):
        path = path[len("/api"):]
    elif path == "/api":
        path = "/"

    method = (event.get("requestContext", {}).get("http", {}) or {}).get("method", "GET")

    fn = routes.get((path, method))
    if fn is None:
        return response(404, {"error": f"no route for {method} {path}"})

    try:
        log.info(json.dumps({
            "route": f"{method} {path}",
            "request_id": event.get("requestContext", {}).get("requestId"),
        }))
        return fn(event)
    except Exception as exc:  # noqa: BLE001 - top-level API guard
        log.exception("handler error")
        return response(500, {"error": "internal error", "detail": str(exc)})
    finally:
        log.info(json.dumps({"route": f"{method} {path}",
                             "duration_ms": round((time.time() - started) * 1000)}))
