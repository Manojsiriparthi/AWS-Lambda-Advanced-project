/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: {
    extend: {
      colors: {
        // FraudLens brand palette - dark "control room" theme
        surface: {
          900: '#0b1120', // page background
          800: '#111827', // cards
          700: '#1f2937', // hover / borders
        },
        accent: {
          DEFAULT: '#38bdf8', // brand cyan
          soft: '#0ea5e9',
        },
        ok: '#22c55e',      // APPROVED
        warn: '#f59e0b',    // PENDING
        danger: '#ef4444',  // REJECTED
      },
      fontFamily: {
        sans: ['Inter', 'system-ui', 'sans-serif'],
      },
    },
  },
  plugins: [],
};
