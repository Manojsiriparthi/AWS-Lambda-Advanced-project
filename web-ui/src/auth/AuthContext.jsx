import React, { createContext, useContext, useEffect, useMemo, useState } from 'react';
import { Auth } from 'aws-amplify';
import { config } from '../config.js';

/**
 * Authentication context.
 *
 * Real mode  : AWS Amplify -> Amazon Cognito User Pool (admins / viewers groups).
 * Mock mode  : fake sessions so the UI is usable before Cognito exists.
 *
 * Role model:
 *   - admins  : dashboard + view details + approve/reject + inject transactions
 *   - viewers : dashboard + view details only
 */
const AuthContext = createContext(null);

// Cognito group names - must match the cognito module definitions.
const GROUP_ADMINS = 'fraudlens-admins';

/** Configure Amplify once, only in real (non-mock) mode. */
function initAmplify() {
  Auth.configure({
    Auth: {
      region: config.cognito.region,
      userPoolId: config.cognito.userPoolId,
      userPoolWebClientId: config.cognito.userPoolClientId,
    },
  });
}

export function AuthProvider({ children }) {
  const [user, setUser] = useState(null); // { username, role, token }
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    // ---- Mock mode: fabricate two demo users, auto-login as admin ----
    if (config.useMocks) {
      setUser(mockUser('admin@fraudlens.io', 'admin'));
      setLoading(false);
      return;
    }

    // ---- Real mode: restore session from Cognito if present ----
    initAmplify();
    (async () => {
      try {
        const session = await Auth.currentAuthenticatedUser();
        setUser(mapCognitoUser(session));
      } catch {
        setUser(null); // not signed in - fine, Login page will show
      } finally {
        setLoading(false);
      }
    })();
  }, []);

  /** Sign in with email + password via Cognito (or mock). */
  async function signIn(username, password) {
    if (config.useMocks) {
      // Demo rule in mock mode: any password works, role by username prefix.
      const role = username.startsWith('admin') ? 'admin' : 'viewer';
      setUser(mockUser(username, role));
      return;
    }
    const cognitoUser = await Auth.signIn(username, password);
    setUser(mapCognitoUser(cognitoUser));
  }

  /** Clear the session. */
  async function signOut() {
    if (!config.useMocks) await Auth.signOut();
    setUser(null);
  }

  /** Admin-only action helper - returns true when the current user may act. */
  const isAdmin = useMemo(() => user?.role === 'admin', [user]);

  const value = { user, loading, isAdmin, signIn, signOut };
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

/** Convert an Amplify/Cognito user object into our slim session shape.
 *
 * The token sent to API Gateway MUST be the ACCESS token, not the ID
 * token: the HTTP API JWT authorizer validates the access token, and
 * the admin-group check in the backend reads cognito:groups from the
 * access token's claims.
 */
function mapCognitoUser(cognitoUser) {
  const session = cognitoUser.signInUserSession;
  const groups = session?.accessToken?.payload['cognito:groups'] ?? [];
  const role = groups.includes(GROUP_ADMINS) ? 'admin' : 'viewer';
  return {
    username: cognitoUser.attributes?.email ?? cognitoUser.username,
    role,
    token: session?.accessToken?.getJwtToken?.() ?? null,
  };
}

/** Build a fake session for mock mode. */
function mockUser(username, role) {
  return { username, role, token: 'mock-token' };
}

/** React hook: access the auth session from any component. */
export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used inside <AuthProvider>');
  return ctx;
}
