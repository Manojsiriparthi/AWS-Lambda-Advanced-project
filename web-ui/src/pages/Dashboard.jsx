import React, { useEffect, useState } from 'react';
import {
  AreaChart,
  Area,
  XAxis,
  YAxis,
  Tooltip,
  ResponsiveContainer,
  PieChart,
  Pie,
  Cell,
  Legend,
} from 'recharts';
import KpiCards from '../components/KpiCards.jsx';
import TransactionTable from '../components/TransactionTable.jsx';
import { useApi } from '../api/client.js';

/** Status colors reused by the donut chart. */
const STATUS_COLORS = {
  APPROVED: '#22c55e',
  PENDING: '#f59e0b',
  REJECTED: '#ef4444',
};

/**
 * Dashboard page:
 *   KPI cards -> volume chart + status donut -> transaction table.
 *
 * All aggregates come from the backend /stats endpoint (api-query Lambda
 * reads the RDS read replica). In mock mode the same shape is computed
 * from the local store - the component is identical either way.
 */
export default function Dashboard() {
  const api = useApi();
  const [stats, setStats] = useState(null);
  const [error, setError] = useState(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const s = await api.getStats();
        if (!cancelled) setStats(s);
      } catch (err) {
        if (!cancelled) setError(err.message);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  if (error) {
    return (
      <div className="rounded-2xl border border-danger/30 bg-danger/10 p-6 text-red-400">
        Failed to load dashboard stats: {error}
      </div>
    );
  }

  if (!stats) {
    return (
      <div className="flex h-64 items-center justify-center">
        <span className="animate-pulse text-accent">Loading dashboard…</span>
      </div>
    );
  }

  /** Donut data for status split. */
  const statusSplit = [
    { name: 'APPROVED', value: stats.approved },
    { name: 'PENDING', value: stats.pending },
    { name: 'REJECTED', value: stats.rejected },
  ];

  const kpi = {
    total: stats.total,
    approved: stats.approved,
    rejected: stats.rejected,
    pending: stats.pending,
    avgRisk: Number(stats.avg_risk ?? 0).toFixed(2),
  };

  return (
    <div className="space-y-8">
      {/* Page title */}
      <div>
        <h1 className="text-2xl font-bold text-white">Transaction Dashboard</h1>
        <p className="mt-1 text-sm text-slate-400">
          Real-time fraud monitoring across the event pipeline.
        </p>
      </div>

      {/* KPI row */}
      <KpiCards stats={kpi} />

      {/* Charts */}
      <div className="grid gap-6 lg:grid-cols-3">
        {/* Volume over time */}
        <div className="rounded-2xl border border-surface-700 bg-surface-800 p-6 lg:col-span-2">
          <h2 className="mb-4 text-sm font-semibold text-white">
            Transaction Volume by Day
          </h2>
          <ResponsiveContainer width="100%" height={240}>
            <AreaChart data={stats.volume_by_day ?? []}>
              <defs>
                <linearGradient id="gOk" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%" stopColor="#22c55e" stopOpacity={0.35} />
                  <stop offset="95%" stopColor="#22c55e" stopOpacity={0} />
                </linearGradient>
                <linearGradient id="gPend" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%" stopColor="#f59e0b" stopOpacity={0.35} />
                  <stop offset="95%" stopColor="#f59e0b" stopOpacity={0} />
                </linearGradient>
                <linearGradient id="gBad" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%" stopColor="#ef4444" stopOpacity={0.35} />
                  <stop offset="95%" stopColor="#ef4444" stopOpacity={0} />
                </linearGradient>
              </defs>
              <XAxis dataKey="day" stroke="#475569" fontSize={12} />
              <YAxis stroke="#475569" fontSize={12} allowDecimals={false} />
              <Tooltip
                contentStyle={{
                  background: '#111827',
                  border: '1px solid #1f2937',
                  borderRadius: 12,
                }}
              />
              <Area type="monotone" dataKey="approved" stroke="#22c55e" fill="url(#gOk)" />
              <Area type="monotone" dataKey="pending" stroke="#f59e0b" fill="url(#gPend)" />
              <Area type="monotone" dataKey="rejected" stroke="#ef4444" fill="url(#gBad)" />
            </AreaChart>
          </ResponsiveContainer>
        </div>

        {/* Status donut */}
        <div className="rounded-2xl border border-surface-700 bg-surface-800 p-6">
          <h2 className="mb-4 text-sm font-semibold text-white">Status Split</h2>
          <ResponsiveContainer width="100%" height={240}>
            <PieChart>
              <Pie
                data={statusSplit}
                dataKey="value"
                nameKey="name"
                innerRadius={55}
                outerRadius={85}
                paddingAngle={4}
              >
                {statusSplit.map((entry) => (
                  <Cell key={entry.name} fill={STATUS_COLORS[entry.name]} />
                ))}
              </Pie>
              <Tooltip
                contentStyle={{
                  background: '#111827',
                  border: '1px solid #1f2937',
                  borderRadius: 12,
                }}
              />
              <Legend
                wrapperStyle={{ fontSize: 12 }}
                formatter={(value) => <span className="text-slate-400">{value}</span>}
              />
            </PieChart>
          </ResponsiveContainer>
        </div>
      </div>

      {/* Transaction list */}
      <TransactionTable />
    </div>
  );
}
