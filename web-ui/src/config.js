/**
 * Central runtime configuration.
 * All values come from Vite env vars (see .env.example) so the same build
 * works for local mock mode, dev, and production (S3 + CloudFront).
 */
export const config = {
  // When true the app runs fully standalone with generated fake data -
  // no Cognito, no API Gateway needed. Used while the backend is built.
  useMocks: import.meta.env.VITE_USE_MOCKS === 'true',

  // REST API (API Gateway stage) - set once infra is deployed
  apiBaseUrl: import.meta.env.VITE_API_BASE_URL ?? '',

  // Cognito (set once infra is deployed)
  cognito: {
    region: import.meta.env.VITE_AWS_REGION ?? 'us-east-1',
    userPoolId: import.meta.env.VITE_COGNITO_USER_POOL_ID ?? '',
    userPoolClientId: import.meta.env.VITE_COGNITO_CLIENT_ID ?? '',
  },
};
