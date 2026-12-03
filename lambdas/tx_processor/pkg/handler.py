"""
FraudLens tx-processor Lambda (Option A pipeline).

Trigger  : SQS — each message is ONE S3 event notification for a single
           raw-transactions/<TXN-ID>.json file.

Pipeline:
    S3 object created -> S3 event notification -> SQS message
    -> this function (one invocation per transaction)
    -> Titan embedding -> Nova Pro scoring -> RDS upsert -> S3 audit log

PARTIAL BATCH RESPONSES: failures return {"batchItemFailures": [...]}
so a single poison message does not retry its SQS batch neighbours.

COLD vs WARM STARTS:
  - Credentials cached in _secret_cache (one Secrets Manager call per
    container lifetime, not per invocation).
  - Bedrock + S3 clients reused across warm invocations.
"""

import json
import logging
import os
import uuid
import datetime
from urllib.parse import unquote_plus

import boto3
import botocore

import db

log = logging.getLogger()
log.setLevel(logging.INFO)

BEDROCK_MODEL    = os.environ.get("BEDROCK_MODEL",    "us.amazon.nova-pro-v1:0")
EMBEDDING_MODEL  = os.environ.get("EMBEDDING_MODEL",  "amazon.titan-embed-text-v2:0")
AUDIT_BUCKET     = os.environ["AUDIT_BUCKET"]
ENVIRONMENT      = os.environ.get("ENVIRONMENT", "prod")
GUARDRAIL_ID     = os.environ.get("GUARDRAIL_ID", "")
GUARDRAIL_VER    = os.environ.get("GUARDRAIL_VERSION", "DRAFT")

s3      = boto3.client("s3")
bedrock = boto3.client("bedrock-runtime")

# ---------------------------------------------------------------------------
# Main Lambda handler
# ---------------------------------------------------------------------------

def handler(event, context):
    failed = []

    for record in event.get("Records", []):
        item_id = record["messageId"]
        try:
            _process(record)
        except Exception as exc:
            log.exception("failed message %s: %s", item_id, exc)
            failed.append({"itemIdentifier": item_id})

    return {"batchItemFailures": failed}


def _process(record):
    """
    One SQS record = one S3 event = one transaction file.

    Flow:
        SQS → Lambda reads S3 file → validates data
            → valid: Bedrock (embed + score) → RDS + S3 audit
            → invalid: raise exception → SQS retries → after 3: DLQ
    """
    s3_event = json.loads(record["body"])
    if not isinstance(s3_event, dict):
        raise ValueError("SQS message body must be an S3 event object")
    s3_records = s3_event.get("Records")
    if not isinstance(s3_records, list) or not s3_records:
        raise ValueError("SQS message contains no S3 event records")

    for s3_record in s3_records:
        bucket = s3_record["s3"]["bucket"]["name"]
        key    = unquote_plus(s3_record["s3"]["object"]["key"])

        resp = s3.get_object(Bucket=bucket, Key=key)
        body = json.loads(resp["Body"].read())
        if not isinstance(body, dict):
            raise ValueError("S3 transaction file must contain a JSON object")
        txn  = body.get("transaction", {})
        if not isinstance(txn, dict):
            raise ValueError("'transaction' must be a JSON object")

        # --- VALIDATION (bad data fails here, NOT inside Bedrock) ---
        # Missing required fields → raises ValueError → SQS retry
        # After 3 retries SQS moves the message to DLQ automatically.
        required = ["transaction_id", "amount", "merchant", "customer_id"]
        missing  = [f for f in required if not txn.get(f)]
        if missing:
            raise ValueError(f"transaction missing required fields: {missing}")

        if not isinstance(txn.get("amount"), (int, float)) or txn["amount"] <= 0:
            raise ValueError(f"invalid amount: {txn.get('amount')}")

        txn_id = txn["transaction_id"]
        log.info(json.dumps({"event": "process_start", "transaction_id": txn_id, "key": key}))

        # --- VALID: send to Bedrock then write to RDS + S3 ---
        embedding = _embed(txn)       # Titan: generate vector
        decision  = _score(txn)       # Nova Pro: APPROVED/REJECTED/PENDING
        _upsert(txn, embedding, decision)   # Lambda writes to RDS
        _audit(txn, decision)               # Lambda writes audit to S3

        log.info(json.dumps({
            "event":          "process_done",
            "transaction_id": txn_id,
            "status":         decision["status"],
            "risk_score":     decision["risk_score"],
        }))


# ---------------------------------------------------------------------------
# Bedrock: Titan Embeddings v2
# ---------------------------------------------------------------------------

def _embed(txn):
    """Generate a 1024-dimension embedding for the transaction."""
    # Build a text summary the embedding model can encode.
    text = (
        f"Transaction: amount {txn.get('amount')} {txn.get('currency','INR')}, "
        f"merchant {txn.get('merchant')}, category {txn.get('category')}, "
        f"channel {txn.get('channel')}, customer {txn.get('customer_id')}"
    )
    resp = bedrock.invoke_model(
        modelId=EMBEDDING_MODEL,
        body=json.dumps({"inputText": text}),
        contentType="application/json",
        accept="application/json",
    )
    result = json.loads(resp["body"].read())
    return result["embedding"]


# ---------------------------------------------------------------------------
# Bedrock: Nova Pro scoring
# ---------------------------------------------------------------------------

_SYSTEM_PROMPT = """You are FraudLens, a financial fraud detection AI.
Analyse the transaction and return ONLY a valid JSON object with these keys:
  status      : "APPROVED" | "PENDING" | "REJECTED"
  risk_score  : float between 0.00 and 1.00 (higher = more risky)
  reason      : one sentence explaining your decision in plain English

Rules:
  - APPROVED  : clear normal spending, risk_score < 0.40
  - PENDING   : uncertain, needs human review, 0.40 <= risk_score < 0.75
  - REJECTED  : high fraud signals, risk_score >= 0.75
  - reason must mention the specific signal that drove the decision.
Return ONLY the JSON — no markdown, no explanation."""


def _score(txn):
    """Call Nova Pro and parse the structured decision."""
    user_msg = json.dumps({
        "amount":      txn.get("amount"),
        "currency":    txn.get("currency", "INR"),
        "merchant":    txn.get("merchant"),
        "category":    txn.get("category"),
        "channel":     txn.get("channel"),
        "customer_id": txn.get("customer_id"),
    })

    body = json.dumps({
        "messages": [
            {"role": "user", "content": [{"text": user_msg}]}
        ],
        "system": [{"text": _SYSTEM_PROMPT}],
        "inferenceConfig": {
            "maxTokens": 200,
            "temperature": 0.1,
        },
    })

    invoke_kwargs = {
        "modelId":      BEDROCK_MODEL,
        "body":         body,
        "contentType":  "application/json",
        "accept":       "application/json",
    }
    # Apply guardrail when configured (blocks PII leakage + off-topic).
    if GUARDRAIL_ID:
        invoke_kwargs["guardrailIdentifier"] = GUARDRAIL_ID
        invoke_kwargs["guardrailVersion"]    = GUARDRAIL_VER

    resp = bedrock.invoke_model(**invoke_kwargs)
    raw = json.loads(resp["body"].read())
    text = raw["output"]["message"]["content"][0]["text"].strip()

    # Strip markdown code fences if the model wrapped the JSON.
    if text.startswith("```"):
        text = text.split("```")[1]
        if text.startswith("json"):
            text = text[4:]
    text = text.strip()

    decision = json.loads(text)
    decision["ai_model"] = BEDROCK_MODEL
    return decision


# ---------------------------------------------------------------------------
# RDS: upsert transaction + pgvector embedding
# ---------------------------------------------------------------------------

def _upsert(txn, embedding, decision):
    con = db.connection()
    try:
        # pg8000 passes a Python list as a PostgreSQL array; pgvector
        # accepts a cast from float8[].
        con.run(
            """
            INSERT INTO transactions (
                transaction_id, customer_id, first_name, last_name,
                amount, currency, merchant, category, channel,
                status, risk_score, ai_reason, ai_model,
                embedding, processed_at
            ) VALUES (
                :tid, :cid, :fn, :ln,
                :amt, :cur, :mer, :cat, :ch,
                :st, :rs, :reason, :model,
                :emb::vector, now()
            )
            ON CONFLICT (transaction_id) DO UPDATE SET
                status       = EXCLUDED.status,
                risk_score   = EXCLUDED.risk_score,
                ai_reason    = EXCLUDED.ai_reason,
                ai_model     = EXCLUDED.ai_model,
                embedding    = EXCLUDED.embedding,
                processed_at = now()
            """,
            tid=txn["transaction_id"],
            cid=txn.get("customer_id", "unknown"),
            fn=txn.get("first_name", ""),
            ln=txn.get("last_name", ""),
            amt=txn.get("amount", 0),
            cur=txn.get("currency", "INR"),
            mer=txn.get("merchant", ""),
            cat=txn.get("category", ""),
            ch=txn.get("channel", "online"),
            st=decision["status"],
            rs=float(decision["risk_score"]),
            reason=decision.get("reason", ""),
            model=decision.get("ai_model", BEDROCK_MODEL),
            emb=embedding,
        )

        con.run(
            """
            INSERT INTO decision_history
                (transaction_id, previous_status, new_status, actor, reason)
            VALUES (:tid, NULL, :st, :actor, :reason)
            ON CONFLICT DO NOTHING
            """,
            tid=txn["transaction_id"],
            st=decision["status"],
            actor=f"ai:{BEDROCK_MODEL}",
            reason=decision.get("reason", ""),
        )
    finally:
        con.close()


# ---------------------------------------------------------------------------
# S3: audit log
# ---------------------------------------------------------------------------

def _audit(txn, decision):
    today = datetime.date.today().isoformat()
    key   = f"ai-outputs/{today}/{txn['transaction_id']}.json"
    s3.put_object(
        Bucket=AUDIT_BUCKET,
        Key=key,
        Body=json.dumps({
            "transaction_id": txn["transaction_id"],
            "decision": decision,
            "processed_at": datetime.datetime.utcnow().isoformat(),
            "environment": ENVIRONMENT,
        }),
        ContentType="application/json",
    )
