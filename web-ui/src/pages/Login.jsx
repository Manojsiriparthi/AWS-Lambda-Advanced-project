import React, { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext.jsx';
import { config } from '../config.js';

/**
 * Split-screen login:
 *  - left : FraudLens brand panel
 *  - right: sign-in form (Cognito in real mode, any-password demo in mock mode)
 */
export default function Login() {
  const { signIn } = useAuth();
  const navigate = useNavigate();
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  async function handleSubmit(e) {
    e.preventDefault();
    setError(null);
    setBusy(true);
    try {
      await signIn(username, password);
      navigate('/'); // auth guard will render the dashboard
    } catch (err) {
      setError(err.message ?? 'Sign-in failed');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="grid min-h-screen lg:grid-cols-2">
      {/* ---------------- Brand panel ---------------- */}
      <div className="relative hidden flex-col justify-between overflow-hidden bg-surface-900 p-12 lg:flex">
        {/* Decorative glow blobs */}
        <div className="absolute -left-24 top-24 h-96 w-96 rounded-full bg-accent/20 blur-3xl" />
        <div className="absolute -right-24 bottom-24 h-72 w-72 rounded-full bg-blue-700/20 blur-3xl" />

        <div className="relative flex items-center gap-2">
          <span className="flex h-10 w-10 items-center justify-center rounded-xl bg-gradient-to-br from-accent-soft to-blue-700 font-bold text-surface-900">
            ⬡
          </span>
          <span className="text-xl font-bold text-white">
            Fraud<span className="text-accent">Lens</span>
          </span>
        </div>

        <div className="relative">
          <h1 className="max-w-md text-4xl font-bold leading-tight text-white">
            See through every transaction.
          </h1>
          <p className="mt-4 max-w-md text-slate-400">
            Event-driven fraud monitoring on AWS — S3, SQS, Lambda, AI agents and
            vector search working together in real time.
          </p>
          <div className="mt-8 flex gap-2">
            {['S3 Events', 'SQS', 'AgentCore', 'pgvector', 'CloudWatch'].map((tag) => (
              <span
                key={tag}
                className="rounded-full border border-surface-700 bg-surface-800/60 px-3 py-1 text-xs text-slate-300"
              >
                {tag}
              </span>
            ))}
          </div>
        </div>

        <p className="relative text-xs text-slate-500">
          © {new Date().getFullYear()} FraudLens — advanced AWS learning project
        </p>
      </div>

      {/* ---------------- Sign-in form ---------------- */}
      <div className="flex items-center justify-center bg-surface-800 p-8">
        <form onSubmit={handleSubmit} className="w-full max-w-sm">
          <h2 className="text-2xl font-bold text-white">Sign in</h2>
          <p className="mt-1 text-sm text-slate-400">
            Use your FraudLens account to continue.
          </p>

          {config.useMocks && (
            <div className="mt-6 rounded-xl border border-warn/30 bg-warn/10 p-3 text-xs leading-relaxed text-amber-300">
              <strong>Mock mode</strong> — backend not connected yet. Any password
              works; username starting with <code>admin</code> gets the admin role
              (e.g. <code>admin@fraudlens.io</code>), anything else signs in as viewer.
            </div>
          )}

          <div className="mt-6 space-y-4">
            <div>
              <label htmlFor="username" className="mb-1.5 block text-sm text-slate-300">
                Email
              </label>
              <input
                id="username"
                type="text"
                required
                value={username}
                onChange={(e) => setUsername(e.target.value)}
                placeholder="admin@fraudlens.io"
                className="w-full rounded-lg border border-surface-700 bg-surface-900 px-3 py-2.5 text-white placeholder-slate-500 focus:border-accent focus:outline-none"
              />
            </div>
            <div>
              <label htmlFor="password" className="mb-1.5 block text-sm text-slate-300">
                Password
              </label>
              <input
                id="password"
                type="password"
                required
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                placeholder="••••••••"
                className="w-full rounded-lg border border-surface-700 bg-surface-900 px-3 py-2.5 text-white placeholder-slate-500 focus:border-accent focus:outline-none"
              />
            </div>
          </div>

          {error && (
            <p className="mt-4 rounded-lg border border-danger/30 bg-danger/10 p-3 text-sm text-red-400">
              {error}
            </p>
          )}

          <button
            type="submit"
            disabled={busy}
            className="mt-6 w-full rounded-lg bg-accent py-2.5 font-semibold text-surface-900 transition hover:bg-accent-soft disabled:opacity-50"
          >
            {busy ? 'Signing in…' : 'Sign in'}
          </button>
        </form>
      </div>
    </div>
  );
}
