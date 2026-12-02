"""
FraudLens dlq-handler Lambda.

Trigger  : SQS DLQ (batch 5, partial-batch responses)
Job      : When a transaction message has failed 3 times in the processing
           queue SQS moves it here automatically.

           This function:
           1. Parses the original S3 event from the failed message.
           2. Reads the transaction JSON from S3 (best-effort).
           3. Writes a FAILED row to RDS so the frontend shows the
              transaction with a reason instead of silence.
           4. Writes an audit log to S3.

           No replay: 3 SQS retries already happened. The data is genuinely
           bad (malformed JSON, missing required fields, permanent Bedrock
           error). Re-queuing would loop forever.
"""

import json
import logging
import os
import datetime
from urllib.parse import unquote_plus

import boto3
import botocore

import db

log = logging.getLogger()
log.setLevel(logging.INFO)

AUDIT_BUCKET = os.environ["AUDIT_BUCKET"]
ENVIRONMENT  = os.environ.get("ENVIRONMENT", "prod")

s3 = boto3.client("s3")


def handler(event, context):
    failed_items = []

    for record in event.get("Records", []):
        item_id = record["messageId"]
        try:
            _handle_failed(record)
        except Exception as exc:
            log.exception("dlq-handler itself failed on %s: %s", item_id, exc)
            failed_items.append({"itemIdentifier": item_id})

    return {"batchItemFailures": failed_items}


def _handle_failed(record):
    raw_body = record["body"]

    # Try to extract the transaction from the S3 event inside the message.
    txn, reason = _extract_transaction(raw_body)

    txn_id = txn.get("transaction_id") if txn else f"UNKNOWN-{record['messageId'][:12].upper()}"

    log.warning(json.dumps({
        "event":          "dlq_message",
        "transaction_id": txn_id,
        "reason":         reason,
        "message_id":     record["messageId"],
        "receive_count":  record.get("attributes", {}).get("ApproximateReceiveCount"),
    }))

    # Write FAILED row to RDS so the frontend shows it.
    _write_failed_to_rds(txn, txn_id, reason)

    # Audit log to S3.
    _write_audit(txn_id, reason, raw_body)


def _extract_transaction(raw_body):
    """
    Try to pull the transaction dict out of the SQS message body.
    The body is the S3 event notification JSON; the transaction JSON
    is in the S3 object the event points to.
    Returns (txn_dict_or_None, reason_string).
    """
    try:
        s3_event = json.loads(raw_body)
        if not isinstance(s3_event, dict):
            return None, "SQS message body was not an S3 event object"
        records  = s3_event.get("Records", [])
        if not isinstance(records, list) or not records:
            return None, "SQS message body had no S3 Records"

        s3_rec = records[0]
        bucket = s3_rec["s3"]["bucket"]["name"]
        key    = unquote_plus(s3_rec["s3"]["object"]["key"])

        resp = s3.get_object(Bucket=bucket, Key=key)
        body = json.loads(resp["Body"].read())
        if not isinstance(body, dict):
            return None, f"S3 object {key} was not a JSON object"
        txn  = body.get("transaction", {})

        if not isinstance(txn, dict) or not txn:
            return None, f"S3 object {key} had no 'transaction' field"

        return txn, f"Processing failed after 3 retries (source: s3://{bucket}/{key})"

    except botocore.exceptions.ClientError as exc:
        return None, f"Could not read S3 object: {exc}"
    except (json.JSONDecodeError, UnicodeDecodeError) as exc:
        return None, f"Malformed JSON in message or S3 object: {exc}"
    except KeyError as exc:
        return None, f"Missing expected field in S3 event: {exc}"


def _write_failed_to_rds(txn, txn_id, reason):
    """
    Insert or update a FAILED row so the frontend always sees the transaction.
    Uses ON CONFLICT so a partial earlier write is overwritten cleanly.
    """
    if txn is None:
        txn = {}

    con = db.connection()
    try:
        con.run(
            """
            INSERT INTO transactions (
                transaction_id, customer_id, first_name, last_name,
                amount, currency, merchant, category, channel,
                status, ai_reason, processed_at
            ) VALUES (
                :tid, :cid, :fn, :ln,
                :amt, :cur, :mer, :cat, :ch,
                'FAILED', :reason, now()
            )
            ON CONFLICT (transaction_id) DO UPDATE SET
                status       = 'FAILED',
                ai_reason    = EXCLUDED.ai_reason,
                processed_at = now()
            """,
            tid=txn_id,
            cid=txn.get("customer_id", "unknown"),
            fn=txn.get("first_name", ""),
            ln=txn.get("last_name", ""),
            amt=txn.get("amount", 0),
            cur=txn.get("currency", "INR"),
            mer=txn.get("merchant", ""),
            cat=txn.get("category", ""),
            ch=txn.get("channel", "online"),
            reason=reason,
        )

        con.run(
            """
            INSERT INTO decision_history
                (transaction_id, previous_status, new_status, actor, reason)
            VALUES (:tid, 'PENDING', 'FAILED', 'system:dlq-handler', :reason)
            ON CONFLICT DO NOTHING
            """,
            tid=txn_id,
            reason=reason,
        )
    finally:
        con.close()


def _write_audit(txn_id, reason, raw_body):
    today = datetime.date.today().isoformat()
    key   = f"dlq-failures/{today}/{txn_id}.json"
    s3.put_object(
        Bucket=AUDIT_BUCKET,
        Key=key,
        Body=json.dumps({
            "transaction_id": txn_id,
            "reason":         reason,
            "failed_at":      datetime.datetime.utcnow().isoformat(),
            "raw_message":    raw_body,
            "environment":    ENVIRONMENT,
        }),
        ContentType="application/json",
    )
