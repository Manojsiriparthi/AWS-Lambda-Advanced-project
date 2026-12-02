import React, { useEffect, useState } from 'react';
import StatusChip from './StatusChip.jsx';
import { useApi } from '../api/client.js';
import { useAuth } from '../auth/AuthContext.jsx';

/**
 * Slide-over drawer with the FULL transaction detail:
 *  - every raw field (who / where / what / when)
 *  - AI Decision panel: risk gauge, model, plain-English reason,
 *    similar transactions from pgvector similarity search
 *  - Admin-only Approve / Reject buttons (only for PENDING rows)
 */
export default function DetailsDrawer({ id, onClose, onDecided }) {
  const api = useApi();
  const { isAdmin } = useAuth();
  const [detail, setDetail] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  // Load the full record (transaction + similar transactions) on open.
  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const res = await api.getTransaction(id);
        if (!cancelled) setDetail(res);
      } catch (err) {
        if (!cancelled) setError(err.message);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [id]);

  /** Admin decision - posts to api-action Lambda (or updates mock store). */
  async function decide(action) {
    setBusy(true);
    try {
      await api.submitDecision(id, action);
      // Re-fetch so the drawer shows the fresh state + manual-override reason.
      const res = await api.getTransaction(id);
      setDetail(res);
      onDecided?.();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  const txn = detail?.transaction;

  return (
    <div className="fixed inset-0 z-40 flex justify-end">
      {/* Backdrop */}
      <div
        className="absolute inset-0 bg-black/60 backdrop-blur-sm"
        onClick={onClose}
      />

      {/* Drawer panel */}
      <aside className="relative h-full w-full max-w-xl overflow-y-auto border-l border-surface-700 bg-surface-800 p-8 shadow-2xl">
        <div className="mb-6 flex items-start justify-between">
          <div>
            <p className="text-xs uppercase tracking-widest text-slate-500">
              Transaction Detail
            </p>
            <h3 className="mt-1 font-mono text-lg text-accent">{id}</h3>
          </div>
          <button
            onClick={onClose}
            className="rounded-lg border border-surface-700 px-3 py-1 text-slate-400 hover:bg-surface-700"
          >
            ✕
          </button>
        </div>

        {error && (
          <p className="rounded-lg border border-danger/30 bg-danger/10 p-3 text-sm text-red-400">
            {error}
          </p>
        )}
        {!detail && !error && (
          <p className="animate-pulse text-slate-400">Loading detail…</p>
        )}

        {txn && (
          <>
            {/* ---------- Status + risk gauge ---------- */}
            <div className="grid grid-cols-2 gap-4">
              <div className="rounded-xl border border-surface-700 bg-surface-900 p-4">
                <p className="text-xs uppercase tracking-wider text-slate-500">Status</p>
                <div className="mt-2">
                  <StatusChip status={txn.status} />
                </div>
              </div>
              <div className="rounded-xl border border-surface-700 bg-surface-900 p-4">
                <p className="text-xs uppercase tracking-wider text-slate-500">
                  AI Risk Score
                </p>
                {/* Horizontal risk gauge - fill width = risk */}
                <div className="mt-3 h-2.5 w-full rounded-full bg-surface-700">
                  <div
                    className={`h-2.5 rounded-full ${
                      txn.risk_score > 0.7
                        ? 'bg-danger'
                        : txn.risk_score > 0.4
                          ? 'bg-warn'
                          : 'bg-ok'
                    }`}
                    style={{ width: `${txn.risk_score * 100}%` }}
                  />
                </div>
                <p className="mt-1.5 text-right text-sm font-semibold text-white">
                  {txn.risk_score?.toFixed(2)} / 1.00
                </p>
              </div>
            </div>

            {/* ---------- AI Decision panel ---------- */}
            <div className="mt-4 rounded-xl border border-accent/25 bg-accent/5 p-4">
              <div className="flex items-center gap-2">
                <span className="flex h-7 w-7 items-center justify-center rounded-lg bg-accent/15 text-sm text-accent">
                  ✦
                </span>
                <h4 className="text-sm font-semibold text-white">AI Decision</h4>
                <span className="ml-auto font-mono text-[11px] text-slate-500">
                  model: {txn.ai_model}
                </span>
              </div>
              <p className="mt-3 text-sm leading-relaxed text-slate-300">
                {txn.ai_reason}
              </p>
            </div>

            {/* ---------- Admin actions (PENDING only) ---------- */}
            {isAdmin && txn.status === 'PENDING' && (
              <div className="mt-4 flex gap-3">
                <button
                  disabled={busy}
                  onClick={() => decide('APPROVED')}
                  className="flex-1 rounded-lg bg-ok/15 py-2.5 font-semibold text-ok ring-1 ring-ok/40 transition hover:bg-ok/25 disabled:opacity-50"
                >
                  ✓ Approve
                </button>
                <button
                  disabled={busy}
                  onClick={() => decide('REJECTED')}
                  className="flex-1 rounded-lg bg-danger/15 py-2.5 font-semibold text-danger ring-1 ring-danger/40 transition hover:bg-danger/25 disabled:opacity-50"
                >
                  ✕ Reject
                </button>
              </div>
            )}
            {!isAdmin && txn.status === 'PENDING' && (
              <p className="mt-4 rounded-lg border border-surface-700 bg-surface-900 p-3 text-xs text-slate-400">
                Pending review — an admin must approve or reject this transaction.
              </p>
            )}

            {/* ---------- Raw transaction fields ---------- */}
            <h4 className="mt-6 text-sm font-semibold text-white">
              Transaction Record
            </h4>
            <dl className="mt-3 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
              <Field label="Customer" value={`${txn.first_name} ${txn.last_name}`} />
              <Field label="Customer ID" value={txn.customer_id} mono />
              <Field
                label="Amount"
                value={`₹${txn.amount?.toLocaleString('en-IN')} ${txn.currency ?? ''}`}
              />
              <Field label="Merchant" value={txn.merchant} />
              <Field label="Category" value={txn.category} />
              <Field label="Channel" value={txn.channel} />
              <Field
                label="Date"
                value={new Date(txn.created_at).toLocaleString('en-IN')}
              />
            </dl>

            {/* ---------- Similar transactions (pgvector) ---------- */}
            <h4 className="mt-6 text-sm font-semibold text-white">
              Similar Transactions
              <span className="ml-2 text-xs font-normal text-slate-500">
                (pgvector similarity)
              </span>
            </h4>
            <div className="mt-3 space-y-2">
              {(detail.similar_transactions ?? []).length === 0 && (
                <p className="text-xs text-slate-500">No similar vectors found.</p>
              )}
              {(detail.similar_transactions ?? []).map((s) => (
                <div
                  key={s.transaction_id}
                  className="flex items-center justify-between rounded-lg border border-surface-700 bg-surface-900 px-4 py-2.5 text-sm"
                >
                  <div>
                    <span className="text-slate-300">{s.merchant}</span>
                    <span className="ml-2 text-slate-500">
                      {s.first_name} {s.last_name}
                    </span>
                  </div>
                  <div className="flex items-center gap-3">
                    <StatusChip status={s.status} />
                    <span className="font-mono text-xs text-accent">
                      sim {s.similarity}
                    </span>
                  </div>
                </div>
              ))}
            </div>
          </>
        )}
      </aside>
    </div>
  );
}

/** Label/value row used in the record grid. */
function Field({ label, value, mono }) {
  return (
    <div>
      <dt className="text-xs uppercase tracking-wider text-slate-500">{label}</dt>
      <dd className={`mt-0.5 text-slate-200 ${mono ? 'font-mono text-xs' : ''}`}>
        {value}
      </dd>
    </div>
  );
}
