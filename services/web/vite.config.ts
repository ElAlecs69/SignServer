import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// Desarrollo: `npm run dev` con el stack levantado (docker compose up) en https://localhost:9443.
export default defineConfig({
  plugins: [react()],
  server: {
    proxy: {
      '/api': { target: 'https://localhost:9443', changeOrigin: true, secure: false },
      '/auth': { target: 'https://localhost:9443', changeOrigin: true, secure: false },
      '/validate': { target: 'https://localhost:9443', changeOrigin: true, secure: false },
      '/signserver': { target: 'https://localhost:9443', changeOrigin: true, secure: false },
    },
  },
  build: { outDir: 'dist', assetsDir: 'assets' },
})
