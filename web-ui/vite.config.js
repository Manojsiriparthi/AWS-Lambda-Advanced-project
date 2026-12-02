import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

/**
 * Vite configuration for FraudLens.
 * - `dev` runs a local dev server with mock mode enabled by default
 *   (no backend needed while infra is being built).
 * - `build` outputs static files for S3 + CloudFront hosting.
 */
export default defineConfig(({ mode }) => ({
  plugins: [react()],
  server: {
    port: 5173,
    // Allow the Cognito Hosted UI redirect back to the dev server.
    allowedHosts: ['localhost'],
  },
  define: {
    // Exposed to src/config.js as import.meta.env.VITE_USE_MOCKS
    'process.env.NODE_ENV': JSON.stringify(mode),
  },
  build: {
    outDir: 'dist',
    sourcemap: false,
  },
}));
