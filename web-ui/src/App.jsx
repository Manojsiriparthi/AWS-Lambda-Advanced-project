import React from 'react';
import { Routes, Route, Navigate } from 'react-router-dom';
import { useAuth } from './auth/AuthContext.jsx';
import Login from './pages/Login.jsx';
import Dashboard from './pages/Dashboard.jsx';
import Injector from './pages/Injector.jsx';
import Layout from './components/Layout.jsx';

/**
 * Top-level routing + auth guard.
 *
 * Public : /login
 * Private: /  (dashboard - any signed-in user)
 *          /injector (admin only - simulate + upload transaction batches)
 */
export default function App() {
  const { user, loading } = useAuth();

  if (loading) {
    return (
      <div className="flex h-screen items-center justify-center">
        <span className="animate-pulse text-accent">Loading FraudLens…</span>
      </div>
    );
  }

  return (
    <Routes>
      <Route path="/login" element={<Login />} />
      <Route
        path="/"
        element={
          user ? (
            <Layout>
              <Dashboard />
            </Layout>
          ) : (
            <Navigate to="/login" replace />
          )
        }
      />
      <Route
        path="/injector"
        element={
          user ? (
            <Layout>
              <Injector />
            </Layout>
          ) : (
            <Navigate to="/login" replace />
          )
        }
      />
      {/* Fallback - unknown paths go home */}
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}
