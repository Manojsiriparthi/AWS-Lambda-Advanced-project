import React from 'react';

/**
 * Colored status chip: APPROVED (green) / PENDING (amber) / REJECTED (red).
 * Used in the table, detail drawer and KPI cards for one consistent look.
 */
const STYLES = {
  APPROVED: 'bg-ok/10 text-ok border-ok/30',
  PENDING: 'bg-warn/10 text-warn border-warn/30',
  REJECTED: 'bg-danger/10 text-danger border-danger/30',
};

export default function StatusChip({ status }) {
  const dot =
    status === 'APPROVED' ? 'bg-ok' : status === 'REJECTED' ? 'bg-danger' : 'bg-warn';
  return (
    <span
      className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-semibold ${
        STYLES[status] ?? 'border-slate-600 text-slate-400'
      }`}
    >
      <span className={`h-1.5 w-1.5 rounded-full ${dot}`} />
      {status}
    </span>
  );
}
