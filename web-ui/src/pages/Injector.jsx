import React, { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { useApi } from '../api/client.js';

/**
 * Admin-only data injector page.
 * Uploads a simulated batch (100 / 500 / 5000) of transactions to the S3
 * raw-transactions prefix - which then flows through the pipeline:
 * S3 -> dispatcher Lambda -> SQS -> tx-processor -> AI agent -> RDS.
 */
const BATCHES = [
  { size: 100, label: 'Small', desc: '100 transactions — quick smoke test' },
  { size: 500, label: 'Medium', desc: '500 transactions — normal load' },
  { size: 5000, label: 'Large', desc: '5,000 transactions — SQS batching & concurrency test' },
];

export default function Injector() {
  const api = useApi();
  const navigate = useNavigate();
  const [result, setResult] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  /** Inject one batch and show the result line. */
  async function inject(size) {
    setBusy(true);
    setError(null);
    setResult(null);
    try {
      const res = await api.injectBatch(size);
      setResult(res.injected ?? size);
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold text-white">Transaction Injector</h1>
        <p className="mt-1 text-sm text-slate-400">
          Simulate realistic transaction batches into the raw S3 bucket and watch
          the event pipeline process them end-to-end.
        </p>
      </div>

      {/* Pipeline reminder strip */}
      <div className="flex flex-wrap items-center gap-2 rounded-2xl border border-surface-700 bg-surface-800 p-4 text-xs text-slate-400">
        <span className="text-slate-500">Flow:</span>
        {['Web UI', 'S3 /raw', 'Dispatcher λ', 'SQS', 'Processor λ', 'AI Agent', 'RDS'].map(
          (step, i) => (
            <React.Fragment key={step}>
              <span className="rounded-lg bg-surface-900 px-3 py-1.5 font-medium text-slate-200">
                {step}
              </span>
              {i < 6 && <span className="text-accent">→</span>}
            </React.Fragment>
          )
        )}
      </div>

      {/* Batch cards */}
      <div className="grid gap-4 md:grid-cols-3">
        {BATCHES.map((b) => (
          <div
            key={b.size}
            className="flex flex-col justify-between rounded-2xl border border-surface-700 bg-surface-800 p-6 transition hover:border-accent/40"
          >
            <div>
              <div className="flex items-baseline justify-between">
                <h2 className="text-lg font-semibold text-white">{b.label} batch</h2>
                <span className="text-2xl font-bold text-accent">
                  {b.size.toLocaleString('en-IN')}
                </span>
              </div>
              <p className="mt-2 text-sm text-slate-400">{b.desc}</p>
            </div>
            <button
              disabled={busy}
              onClick={() => inject(b.size)}
              className="mt-6 rounded-lg bg-accent py-2.5 text-sm font-semibold text-surface-900 transition hover:bg-accent-soft disabled:opacity-50"
            >
              {busy ? 'Injecting…' : 'Inject to S3'}
            </button>
          </div>
        ))}
      </div>

      {/* Result / error feedback */}
      {result && (
        <div className="rounded-2xl border border-ok/30 bg-ok/10 p-4 text-sm text-ok">
          ✓ Injected {result.toLocaleString('en-IN')} transactions. They are now
          flowing through the pipeline — watch statuses change from PENDING on the{' '}
          <button
            onClick={() => navigate('/')}
            className="underline underline-offset-2"
          >
            dashboard
          </button>
          .
        </div>
      )}
      {error && (
        <div className="rounded-2xl border border-danger/30 bg-danger/10 p-4 text-sm text-red-400">
          {error}
        </div>
      )}
    </div>
  );
}
