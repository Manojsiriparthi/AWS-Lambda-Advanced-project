import React from 'react';
import { NavLink, useNavigate } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext.jsx';

/**
 * App shell: brand header + nav + content slot.
 * Admin-only "Injector" nav entry renders only for the admins group.
 */
export default function Layout({ children }) {
  const { user, isAdmin, signOut } = useAuth();
  const navigate = useNavigate();

  async function handleSignOut() {
    await signOut();
    navigate('/login');
  }

  return (
    <div className="min-h-screen">
      {/* ---------- Header ---------- */}
      <header className="sticky top-0 z-30 border-b border-surface-700 bg-surface-800/80 backdrop-blur">
        <div className="mx-auto flex h-16 max-w-7xl items-center justify-between px-6">
          {/* Brand */}
          <NavLink to="/" className="flex items-center gap-2">
            {/* Logo mark: a lens circle with a scanning line */}
            <span className="relative flex h-9 w-9 items-center justify-center rounded-xl bg-gradient-to-br from-accent-soft to-blue-700 font-bold text-surface-900">
              ⬡
            </span>
            <span className="text-lg font-bold tracking-tight text-white">
              Fraud<span className="text-accent">Lens</span>
            </span>
          </NavLink>

          {/* Nav */}
          <nav className="flex items-center gap-1">
            <NavTab to="/" label="Dashboard" />
            {isAdmin && <NavTab to="/injector" label="Injector" />}

            {/* User chip */}
            <div className="ml-4 flex items-center gap-3 border-l border-surface-700 pl-4">
              <div className="text-right text-sm leading-tight">
                <div className="font-medium text-white">{user?.username}</div>
                <div className="text-xs uppercase tracking-wide text-accent">
                  {user?.role}
                </div>
              </div>
              <button
                onClick={handleSignOut}
                className="rounded-lg border border-surface-700 px-3 py-1.5 text-sm text-slate-300 hover:bg-surface-700"
              >
                Sign out
              </button>
            </div>
          </nav>
        </div>
      </header>

      {/* ---------- Page content ---------- */}
      <main className="mx-auto max-w-7xl px-6 py-8">{children}</main>
    </div>
  );
}

/** Single nav tab with active styling. */
function NavTab({ to, label }) {
  return (
    <NavLink
      to={to}
      className={({ isActive }) =>
        `rounded-lg px-4 py-2 text-sm font-medium transition-colors ${
          isActive ? 'bg-accent/10 text-accent' : 'text-slate-400 hover:text-white'
        }`
      }
    >
      {label}
    </NavLink>
  );
}
