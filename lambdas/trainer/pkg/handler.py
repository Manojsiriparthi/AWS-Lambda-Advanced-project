"""
FraudLens trainer Lambda.

Trigger  : EventBridge daily cron (02:30 UTC)
Job      :
  1. Read curated training samples from S3 training-data/
  2. For each sample generate a Titan embedding
  3. Upsert the embedding into RDS pgvector (transaction_id must exist)
  4. Write a training-run summary to S3 audit/training-runs/

This refreshes the vector store so the tx-processor's pgvector similarity
lookups ("similar transactions") stay current as more data accumulates.

Bedrock fine-tuning is NOT used here — Nova Pro is a Foundation Model
(no fine-tuning API). The "training" here is:
  - Refreshing embeddings for labeled historical transactions
  - The pgvector HNSW index rebuilds on the next pg_cron or autovacuum
  - Future: few-shot prompt injection from a curated examples file in S3
"""

import datetime
import json
import logging
import os

import boto3

import db

log = logging.getLogger()
log.setLevel(logging.INFO)

DATA_BUCKET     = os.environ["DATA_BUCKET"]
AUDIT_BUCKET    = os.environ["AUDIT_BUCKET"]
EMBEDDING_MODEL = os.environ.get("EMBEDDING_MODEL", "amazon.titan-embed-text-v2:0")
ENVIRONMENT     = os.environ.get("ENVIRONMENT", "prod")
TRAINING_PREFIX = "training-data/"

bedrock = boto3.client("bedrock-runtime")
s3      = boto3.client("s3")


def handler(event, context):
    """Daily training refresh."""
    run_id    = datetime.datetime.utcnow().strftime("%Y%m%d-%H%M%S")
    processed = 0
    skipped   = 0
    errors    = 0

    log.info(json.dumps({"event": "training_start", "run_id": run_id}))

    # List all training sample files.
    paginator = s3.get_paginator("list_objects_v2")
    pages     = paginator.paginate(Bucket=DATA_BUCKET, Prefix=TRAINING_PREFIX)

    for page in pages:
        for obj in page.get("Contents", []):
            key = obj["Key"]
            if not key.endswith(".json"):
                continue
            try:
                _process_sample(key)
                processed += 1
            except SkipSample as exc:
                log.info(json.dumps({"event": "skip", "key": key, "reason": str(exc)}))
                skipped += 1
            except Exception as exc:
                log.exception("failed to process sample %s: %s", key, exc)
                errors += 1

    summary = {
        "run_id":    run_id,
        "processed": processed,
        "skipped":   skipped,
        "errors":    errors,
        "run_at":    datetime.datetime.utcnow().isoformat(),
    }

    _write_run_summary(run_id, summary)

    log.info(json.dumps({"event": "training_done", **summary}))

    # Raise if any errors so EventBridge marks the execution failed
    # and CloudWatch shows it on the observability dashboard.
    if errors > 0:
        raise RuntimeError(f"training run {run_id} had {errors} errors — check logs")

    return summary


class SkipSample(Exception):
    """Non-fatal: the sample exists in S3 but can't be used yet."""


def _process_sample(key):
    """
    Training sample format (S3 JSON):
    {
        "transaction_id": "TXN-...",
        "final_status":   "APPROVED" | "REJECTED",
        "transaction": { ... full txn fields ... }
    }
    """
    resp   = s3.get_object(Bucket=DATA_BUCKET, Key=key)
    sample = json.loads(resp["Body"].read())

    txn    = sample.get("transaction", {})
    txn_id = txn.get("transaction_id") or sample.get("transaction_id")
    status = sample.get("final_status", "").upper()

    if not txn_id:
        raise SkipSample("no transaction_id in sample")
    if status not in ("APPROVED", "REJECTED", "PENDING"):
        raise SkipSample(f"invalid final_status '{status}'")

    # Build a text representation for the embedding.
    text = (
        f"Transaction: amount {txn.get('amount')} {txn.get('currency','INR')}, "
        f"merchant {txn.get('merchant')}, category {txn.get('category')}, "
        f"channel {txn.get('channel')}, customer {txn.get('customer_id')}, "
        f"final_outcome {status}"
    )

    resp_embed = bedrock.invoke_model(
        modelId=EMBEDDING_MODEL,
        body=json.dumps({"inputText": text}),
        contentType="application/json",
        accept="application/json",
    )
    embedding = json.loads(resp_embed["body"].read())["embedding"]

    # Upsert embedding into the transactions table.
    # The row must already exist (written by tx-processor); if not, skip.
    con = db.connection()
    try:
        rows = con.run(
            "SELECT 1 FROM transactions WHERE transaction_id = :i",
            i=txn_id,
        )
        if not rows:
            raise SkipSample(f"transaction_id {txn_id} not found in RDS yet")

        con.run(
            """
            UPDATE transactions
            SET embedding = :emb::vector,
                status    = :st
            WHERE transaction_id = :i
            """,
            emb=embedding,
            st=status,
            i=txn_id,
        )

        # Record this as a training sample in the feedback table.
        con.run(
            """
            INSERT INTO training_samples (transaction_id, final_status)
            VALUES (:tid, :st)
            ON CONFLICT DO NOTHING
            """,
            tid=txn_id,
            st=status,
        )
    finally:
        con.close()


def _write_run_summary(run_id, summary):
    today = datetime.date.today().isoformat()
    key   = f"training-runs/{today}/{run_id}.json"
    s3.put_object(
        Bucket=AUDIT_BUCKET,
        Key=key,
        Body=json.dumps(summary),
        ContentType="application/json",
    )
