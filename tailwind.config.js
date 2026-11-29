/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{ts,tsx}'],
  theme: {
    extend: {
      fontFamily: { sans: ['Tajawal', 'sans-serif'] },
      colors: {
        ink: 'var(--ink)',
        muted: 'var(--muted)',
        faint: 'var(--faint)',
        panel: 'var(--panel)',
        line: 'var(--line)',
        overlay: 'var(--overlay)',
        oncolor: '#ffffff',
        accent: {
          sky: 'var(--a-sky)',
          emerald: 'var(--a-emerald)',
          amber: 'var(--a-amber)',
          red: 'var(--a-red)',
          violet: 'var(--a-violet)',
        },
        tint: {
          sky: 'var(--t-sky)',
          emerald: 'var(--t-emerald)',
          amber: 'var(--t-amber)',
          red: 'var(--t-red)',
          violet: 'var(--t-violet)',
        },
      },
      keyframes: {
        shine: { '0%': { transform: 'translateX(-120%)' }, '100%': { transform: 'translateX(220%)' } },
        float: { '0%,100%': { transform: 'translateY(0)' }, '50%': { transform: 'translateY(-6px)' } },
      },
      animation: {
        shine: 'shine 2.6s ease-in-out infinite',
        float: 'float 3s ease-in-out infinite',
      },
    },
  },
  plugins: [],
}
