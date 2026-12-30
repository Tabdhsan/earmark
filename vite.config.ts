import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { VitePWA } from 'vite-plugin-pwa'
import pkg from './package.json'

export default defineConfig({
  define: {
    // Shown in feedback tickets. The build time tells deploys of the same version apart.
    __APP_BUILD__: JSON.stringify(`${pkg.version} (built ${new Date().toISOString().slice(0, 16)}Z)`)
  },
  plugins: [
    react(),
    tailwindcss(),
    VitePWA({
      registerType: 'autoUpdate',
      includeAssets: ['favicon.svg', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png'],
      manifest: {
        name: 'Earmark',
        short_name: 'Earmark',
        description: 'Your audiobook library',
        theme_color: '#0b0f17',
        background_color: '#0b0f17',
        display: 'standalone',
        orientation: 'portrait',
        start_url: '/',
        icons: [
          { src: 'icon-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'icon-512.png', sizes: '512x512', type: 'image/png' },
          { src: 'icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' }
        ]
      },
      workbox: {
        // Never cache the API/stream/login routes — always hit the network (and the proxy).
        navigateFallbackDenylist: [/^\/api/, /^\/login/, /^\/s\//],
        runtimeCaching: [
          {
            urlPattern: ({ url }) => url.pathname.startsWith('/api/') || url.pathname.startsWith('/login') || url.pathname.startsWith('/s/'),
            handler: 'NetworkOnly'
          }
        ]
      },
      devOptions: { enabled: false }
    })
  ],
  // Dev-only proxy so `npm run dev` can talk to a real ABS server without the Express layer.
  server: {
    proxy: {
      '/api': { target: process.env.ABS_BASE_URL || 'http://100.96.209.127:13378', changeOrigin: true },
      '/login': { target: process.env.ABS_BASE_URL || 'http://100.96.209.127:13378', changeOrigin: true },
      '/s': { target: process.env.ABS_BASE_URL || 'http://100.96.209.127:13378', changeOrigin: true }
    }
  }
})
