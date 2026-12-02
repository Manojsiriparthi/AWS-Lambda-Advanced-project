import React, { useEffect, useState } from 'react';
import StatusChip from './StatusChip.jsx';
import DetailsDrawer from './DetailsDrawer.jsx';
import { useApi } from '../api/client.js';

/**
 * Main transaction table.
 * - Status filter tabs (ALL / APPROVED / PENDING / REJECTED)
 * - Pagination (25 rows / page)
 * - "View Details" opens the DetailsDrawer with the AI decision panel.
 *
 * Columns requested: customer first/last name, status, transaction date, view details.
 */
const PAGE_SIZE = 25;

export default function TransactionTable() {
  const api = useApi();
  const [status, setStatus] = useState('ALL');
  const [page, setPage] = useState(1);
  const [rows, setRows] = useState([]);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(null);
  const [selectedId, setSelectedId] = useState(null);

  // Re-fetch whenever the filter, page (or a decision update) changes.
  // `refreshKey` bumps after approve/reject in the drawer.
  const [refreshKey, setRefreshKey] = useState(0);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      setLoading(true);
      setError(null);
      try {
        const res = await api.listTransactions({ status, page, pageSize: PAGE_SIZE });
        if (!cancelled) {
          setRows(res.items);
          setTotal(res.total);
        }
      } catch (err) {
        if (!cancelled) setError(err.message);
      } finally {
        if (!cancelled) setLoading(false);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [status, page, refreshKey]);

  const totalPages = Math.max(1, Math.ceil(total / PAGE_SIZE));

  return (
    <section className="rounded-2xl border border-surface-700 bg-surface-800">
      {/* Header + filter tabs */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-surface-700 px-6 py-4">
        <h2 className="text-lg font-semibold text-white">All Transactions</h2>
        <div className="flex gap-1 rounded-lg bg-surface-900 p-1">
          {['ALL', 'APPROVED', 'PENDING', 'REJECTED'].map((s) => (
            <button
              key={s}
              onClick={() => {
                setStatus(s);
                setPage(1);
              }}
              className={`rounded-md px-3 py-1.5 text-xs font-semibold transition ${
                status === s
                  ? 'bg-accent text-surface-900'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              {s}
            </button>
          ))}
        </div>
      </div>

      {/* Table */}
      <div className="overflow-x-auto">
        <table className="w-full text-sm">
          <thead>
            <tr className="border-b border-surface-700 text-left text-xs uppercase tracking-wider text-slate-500">
              <th className="px-6 py-3">Transaction</th>
              <th className="px-6 py-3">Customer</th>
              <th className="px-6 py-3">Merchant</th>
              <th className="px-6 py-3">Amount</th>
              <th className="px-6 py-3">Risk</th>
              <th className="px-6 py-3">Status</th>
              <th className="px-6 py-3">Date</th>
              <th className="px-6 py-3 text-right">Action</th>
            </tr>
          </thead>
          <tbody>
            {loading && (
              <tr>
                <td colSpan={8} className="px-6 py-10 text-center text-slate-400">
                  Loading transactions…
                </td>
              </tr>
            )}
            {error && (
              <tr>
                <td colSpan={8} className="px-6 py-10 text-center text-danger">
                  {error}
                </td>
              </tr>
            )}
            {!loading &&
              !error &&
              rows.map((t) => (
                <tr
                  key={t.transaction_id}
                  className="border-b border-surface-700/50 transition hover:bg-surface-700/30"
                >
                  <td className="px-6 py-3 font-mono text-xs text-accent">
                    {t.transaction_id}
                  </td>
                  <td className="px-6 py-3 text-white">
                    {t.first_name} {t.last_name}
                  </td>
                  <td className="px-6 py-3 text-slate-300">
                    {t.merchant}
                    <span className="ml-2 text-xs text-slate-500">{t.category}</span>
                  </td>
                  <td className="px-6 py-3 text-white">
                    ₹{t.amount.toLocaleString('en-IN')}
                  </td>
                  <td className="px-6 py-3">
                    <span
                      className={
                        t.risk_score > 0.7 ? 'text-danger' : t.risk_score > 0.4 ? 'text-warn' : 'text-ok'
                      }
                    >
                      {t.risk_score?.toFixed(2)}
                    </span>
                  </td>
                  <td className="px-6 py-3">
                    <StatusChip status={t.status} />
                  </td>
                  <td className="px-6 py-3 text-slate-400">
                    {new Date(t.created_at).toLocaleDateString('en-IN', {
                      day: '2-digit',
                      month: 'short',
                      year: 'numeric',
                    })}
                  </td>
                  <td className="px-6 py-3 text-right">
                    <button
                      onClick={() => setSelectedId(t.transaction_id)}
                      className="rounded-lg border border-accent/40 px-3 py-1.5 text-xs font-semibold text-accent hover:bg-accent/10"
                    >
                      View Details
                    </button>
                  </td>
                </tr>
              ))}
          </tbody>
        </table>
      </div>

      {/* Pagination */}
      <div className="flex items-center justify-between px-6 py-3 text-xs text-slate-400">
        <span>
          {total} transactions · page {page} of {totalPages}
        </span>
        <div className="flex gap-2">
          <button
            disabled={page <= 1}
            onClick={() => setPage((p) => p - 1)}
            className="rounded border border-surface-700 px-3 py-1 disabled:opacity-40 hover:bg-surface-700"
          >
            Prev
          </button>
          <button
            disabled={page >= totalPages}
            onClick={() => setPage((p) => p + 1)}
            className="rounded border border-surface-700 px-3 py-1 disabled:opacity-40 hover:bg-surface-700"
          >
            Next
          </button>
        </div>
      </div>

      {/* Detail drawer - selected transaction */}
      {selectedId && (
        <DetailsDrawer
          id={selectedId}
          onClose={() => setSelectedId(null)}
          onDecided={() => setRefreshKey((k) => k + 1)}
        />
      )}
    </section>
  );
}
