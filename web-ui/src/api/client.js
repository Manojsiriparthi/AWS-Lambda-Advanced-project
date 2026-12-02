import { config } from '../config.js';
import { generateTransactions } from './mockData.js';
import { useAuth } from '../auth/AuthContext.jsx';

/**
 * API client.
 * All backend access goes through here so switching mock -> real is a
 * single config flag (VITE_USE_MOCKS).
 *
 * Backend contract (matches the api-query / api-action Lambdas):
 *   GET  /transactions?status=&page=  -> { items, total, page }
 *   GET  /transactions/:id             -> { transaction, similar_transactions }
 *   GET  /stats                        -> { total, approved, rejected, pending,
 *                                           avg_risk, volume_by_day }
 *   POST /transactions/:id/decision   -> { action: APPROVED | REJECTED }
 *   POST /inject                       -> { batch_size }
 */

// In-memory store for mock mode (persists decisions during the session).
let mockStore = generateTransactions();

/** Compute dashboard aggregates over the mock store (mirrors /stats). */
function mockStats() {
  const count = (s) => mockStore.filter((t) => t.status === s).length;
  const byDay = {};
  for (const t of mockStore) {
    const day = new Date(t.created_at).toLocaleDateString('en-IN', {
      day: '2-digit',
      month: 'short',
    });
    byDay[day] ??= { day, approved: 0, pending: 0, rejected: 0 };
    byDay[day][t.status.toLowerCase()] += 1;
  }
  return {
    total: mockStore.length,
    approved: count('APPROVED'),
    rejected: count('REJECTED'),
    pending: count('PENDING'),
    avg_risk:
      mockStore.reduce((a, t) => a + (t.risk_score ?? 0), 0) /
      Math.max(1, mockStore.length),
    volume_by_day: Object.values(byDay).sort((a, b) =>
      a.day.localeCompare(b.day)
    ),
  };
}

export function useApi() {
  const { user, isAdmin } = useAuth();

  /** Authenticated fetch wrapper (JWT from Cognito in real mode). */
  async function call(method, path, body) {
    const res = await fetch(`${config.apiBaseUrl}${path}`, {
      method,
      headers: {
        'Content-Type': 'application/json',
        ...(user?.token ? { Authorization: `Bearer ${user.token}` } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (!res.ok) {
      const detail = await res.text().catch(() => '');
      throw new Error(`API ${res.status}: ${detail || res.statusText}`);
    }
    return res.json();
  }

  return {
    /** Dashboard aggregates + daily volume series. */
    async getStats() {
      if (config.useMocks) return mockStats();
      return call('GET', '/stats');
    },

    /** List transactions with optional status filter + pagination. */
    async listTransactions({ status, page = 1, pageSize = 25 } = {}) {
      if (config.useMocks) {
        let items = mockStore;
        if (status && status !== 'ALL') items = items.filter((t) => t.status === status);
        const total = items.length;
        items = items.slice((page - 1) * pageSize, page * pageSize);
        return { items, total, page };
      }
      const qs = new URLSearchParams({ page, page_size: pageSize });
      if (status && status !== 'ALL') qs.set('status', status);
      return call('GET', `/transactions?${qs}`);
    },

    /** Full detail for one transaction (AI decision + similar-txn vectors). */
    async getTransaction(id) {
      if (config.useMocks) {
        const txn = mockStore.find((t) => t.transaction_id === id);
        if (!txn) throw new Error('Not found');
        const similar = mockStore
          .filter((t) => t.transaction_id !== id && t.merchant === txn.merchant)
          .slice(0, 3)
          .map((t) => ({ ...t, similarity: (0.6 + Math.random() * 0.35).toFixed(2) }));
        return { transaction: txn, similar_transactions: similar };
      }
      return call('GET', `/transactions/${id}`);
    },

    /** Admin action: approve or reject a PENDING transaction. */
    async submitDecision(id, action) {
      if (!isAdmin) throw new Error('Only admins can approve or reject');
      if (config.useMocks) {
        const txn = mockStore.find((t) => t.transaction_id === id);
        if (!txn) throw new Error('Not found');
        txn.status = action;
        txn.ai_reason = `Manual ${action.toLowerCase()} by admin ${user.username}. Overrides AI decision.`;
        return { ok: true };
      }
      return call('POST', `/transactions/${id}/decision`, { action });
    },

    /** Admin action: inject a simulated batch into the S3 raw bucket. */
    async injectBatch(batchSize) {
      if (!isAdmin) throw new Error('Only admins can inject transactions');
      if (config.useMocks) {
        const fresh = generateTransactions(batchSize, Date.now() % 100000).map((t) => ({
          ...t,
          status: 'PENDING',
          created_at: new Date().toISOString(),
        }));
        mockStore = [...fresh, ...mockStore];
        return { injected: batchSize };
      }
      return call('POST', '/inject', { batch_size: batchSize });
    },
  };
}
