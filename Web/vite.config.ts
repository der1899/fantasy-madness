import path from 'node:path'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig, type ProxyOptions } from 'vite'

// The Vapor server the app talks to. Development uses the everyday server on
// 8080; Playwright sets API_TARGET to the UI test server on 8081
// (docs/Web_Client_Plan.md §3.2: same address for app and API, no CORS).
const apiTarget = process.env.API_TARGET ?? 'http://localhost:8080'

// Every path the Vapor server answers. Anything else is the web app.
const apiPaths = ['/health', '/auth', '/me', '/leagues', '/invites', '/tournament', '/admin']

// Some web routes share a prefix with the API (`/leagues/:id/team` vs
// `GET /leagues/{id}`). A browser loading a page asks for HTML, which the API
// never serves, so those requests get the web app instead of the proxy.
const servePagesLocally: ProxyOptions['bypass'] = (req) =>
    req.method === 'GET' && req.headers.accept?.includes('text/html') ? '/index.html' : undefined

const proxy: Record<string, ProxyOptions> = {
    ...Object.fromEntries(
        apiPaths.map((p) => [p, { target: apiTarget, bypass: servePagesLocally }]),
    ),
    '/ws': { target: apiTarget, ws: true },
}

// https://vite.dev/config/
export default defineConfig({
    plugins: [react(), tailwindcss()],
    resolve: {
        alias: { '@': path.resolve(import.meta.dirname, 'src') },
    },
    server: { proxy },
    preview: { proxy },
})
