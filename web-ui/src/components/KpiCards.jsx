import React from 'react';

/**
 * Top KPI row: Total, Approved, Rejected, Pending, Avg risk score.
 * Each card takes a label, value, accent color and an icon character.
 */
export default function KpiCards({ stats }) {
  const cards = [
    { label: 'Total Transactions', value: stats.total, color: 'text-accent', icon: 'Σ' },
    { label: 'Approved', value: stats.approved, color: 'text-ok', icon: '✓' },
    { label: 'Rejected', value: stats.rejected, color: 'text-danger', icon: '✕' },
    { label: 'Pending Review', value: stats.pending, color: 'text-warn', icon: '⏳' },
    {
      label: 'Avg Risk Score',
      value: stats.avgRisk,
      color: 'text-accent',
      icon: '%',
    },
  ];

  return (
    <div className="grid grid-cols-2 gap-4 md:grid-cols-5">
      {cards.map((c) => (
        <div
          key={c.label}
          className="rounded-2xl border border-surface-700 bg-surface-800 p-5 transition hover:border-accent/40"
        >
          <div className="flex items-center justify-between">
            <span className="text-xs font-medium uppercase tracking-wider text-slate-400">
              {c.label}
            </span>
            <span className={`text-sm ${c.color}`}>{c.icon}</span>
          </div>
          <div className={`mt-3 text-3xl font-bold ${c.color}`}>{c.value}</div>
        </div>
      ))}
    </div>
  );
}
