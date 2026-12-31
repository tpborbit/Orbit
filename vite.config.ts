import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig } from 'vite'
import { offlineServiceWorker, websiteOnlyOnline } from './sw-plugin.ts'

// Relative base + HashRouter means the built app works on any static host
// (Vercel, Cloudflare Pages, GitHub Pages, Netlify) without server rewrites.
export default defineConfig({
  base: './',
  plugins: [react(), tailwindcss(), offlineServiceWorker(), websiteOnlyOnline()],
  build: {
    target: 'es2022',
    chunkSizeWarningLimit: 1500,
    // date-fns in one chunk of its own: left to itself the bundler put pieces of it (used everywhere) inside the
    // canvas library's chunk, so every start loaded Konva too
    rolldownOptions: {
      output: {
        codeSplitting: {
          groups: [{ name: 'date-fns', test: /node_modules[\\/]date-fns[\\/]/, includeDependenciesRecursively: false }],
        },
      },
    },
  },
  test: {
    environment: 'node',
    include: ['src/**/*.test.ts'],
  },
} as Parameters<typeof defineConfig>[0])
