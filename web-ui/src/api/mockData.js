/**
 * Deterministic fake-data generator for mock mode.
 * Produces realistic transactions with AI-style decisions so every part of
 * the UI (KPIs, table, details, admin actions) can be exercised offline.
 *
 * The shape mirrors the RDS `transactions` table the backend will expose,
 * so swapping mock mode off later requires zero UI changes.
 */

const FIRST_NAMES = ['Aarav', 'Priya', 'Rahul', 'Sneha', 'Vikram', 'Ananya', 'Karan', 'Meera', 'Rohit', 'Divya', 'Arjun', 'Kavya'];
const LAST_NAMES = ['Sharma', 'Patel', 'Reddy', 'Nair', 'Iyer', 'Gupta', 'Singh', 'Rao', 'Mehta', 'Bose'];
const MERCHANTS = ['Amazon', 'Flipkart', 'Uber', 'Swiggy', 'IRCTC', 'Apple Store', 'Myntra', 'BigBasket', 'Air India', 'Steam'];
const CATEGORIES = ['Electronics', 'Travel', 'Food', 'Groceries', 'Gaming', 'Fashion'];

/** Simple seeded RNG so the same data renders on every reload. */
function mulberry32(seed) {
  return function () {
    seed |= 0; seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** AI-style decision reason templates per status. */
const REASONS = {
  APPROVED: [
    'Spending pattern matches customer history. Amount within 1.2x of average basket for this merchant category.',
    'Device and geo-location consistent with the last 14 transactions. No anomalies detected.',
  ],
  REJECTED: [
    'Amount is 4.6x the customer average and merchant category was flagged in 3 similar fraud patterns (vector match score 0.91).',
    'Card-not-present transaction from a new device in a high-risk country 7 minutes after a domestic POS purchase - velocity anomaly.',
  ],
  PENDING: [
    'Amount 2.8x customer average with partial merchant-history match. Awaiting additional verification signals before auto-decision.',
    'New merchant category for this customer; insufficient historical vectors (similarity below 0.55). Flagged for human review.',
  ],
};

/** Simulate the AI agent's decision for one transaction. */
function decide(rnd, amount) {
  const r = rnd();
  // Weighted: mostly approved, some rejected/pending - fraud-like distribution.
  const status = r < 0.78 ? 'APPROVED' : r < 0.9 ? 'PENDING' : 'REJECTED';
  const base = status === 'REJECTED' ? 0.75 : status === 'PENDING' ? 0.45 : 0.12;
  const riskScore = Math.min(0.99, base + rnd() * 0.2).toFixed(2);
  const templates = REASONS[status];
  return {
    status,
    risk_score: Number(riskScore),
    ai_reason: templates[Math.floor(rnd() * templates.length)],
    ai_model: 'nova-pro (mock)',
  };
}

/** Build N transactions across the last 7 days. */
export function generateTransactions(count = 150, seed = 42) {
  const rnd = mulberry32(seed);
  const now = Date.now();
  return Array.from({ length: count }, (_, i) => {
    const first = FIRST_NAMES[Math.floor(rnd() * FIRST_NAMES.length)];
    const last = LAST_NAMES[Math.floor(rnd() * LAST_NAMES.length)];
    const decision = decide(rnd);
    return {
      transaction_id: `TXN-${String(now).slice(-6)}-${String(i + 1).padStart(5, '0')}`,
      first_name: first,
      last_name: last,
      customer_id: `CUS-${1000 + Math.floor(rnd() * 400)}`,
      amount: Number((20 + rnd() * 4800).toFixed(2)),
      currency: 'INR',
      merchant: MERCHANTS[Math.floor(rnd() * MERCHANTS.length)],
      category: CATEGORIES[Math.floor(rnd() * CATEGORIES.length)],
      channel: rnd() < 0.7 ? 'online' : 'pos',
      created_at: new Date(now - Math.floor(rnd() * 7 * 24 * 3600) * 1000).toISOString(),
      // Decision fields produced by the AI agent (AgentCore + Nova Pro)
      ...decision,
    };
  }).sort((a, b) => new Date(b.created_at) - new Date(a.created_at));
}
