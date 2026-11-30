import path from 'node:path'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig, type Plugin, type ProxyOptions } from 'vite'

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

// Content Security Policy for built pages (docs/Web_Client_Plan.md §3.3): only
// this site's own scripts can run, which limits what injected code could do
// with the saved login token. Build only: the dev server injects scripts and
// styles for hot reload. Styles allow inline because UI components set them.
// `frame-ancestors` can't be set from a meta tag; the server adds it in W11.
const contentSecurityPolicy = [
    "default-src 'self'",
    "script-src 'self'",
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data:",
    "font-src 'self'",
    "connect-src 'self'",
    "base-uri 'self'",
    "form-action 'self'",
    "object-src 'none'",
].join('; ')

function contentSecurityPolicyMeta(): Plugin {
    return {
        name: 'content-security-policy-meta',
        apply: 'build',
        transformIndexHtml: () => [
            {
                tag: 'meta',
                attrs: { 'http-equiv': 'Content-Security-Policy', content: contentSecurityPolicy },
                injectTo: 'head-prepend',
            },
        ],
    }
}

// https://vite.dev/config/
export default defineConfig({
    plugins: [react(), tailwindcss(), contentSecurityPolicyMeta()],
    resolve: {
        alias: { '@': path.resolve(import.meta.dirname, 'src') },
    },
    server: { proxy },
    preview: { proxy },
    build: {
        rolldownOptions: {
            output: {
                // Libraries in their own files (W12c): they change far less
                // often than the app, so browsers keep them cached across
                // app updates. Screens load on demand (src/app/routes.tsx).
                codeSplitting: {
                    groups: [
                        {
                            name: 'react',
                            test: /node_modules[\\/](react|react-dom|scheduler)[\\/]/,
                        },
                        { name: 'router', test: /node_modules[\\/]react-router[\\/]/ },
                        { name: 'data', test: /node_modules[\\/](@tanstack|zod)[\\/]/ },
                    ],
                },
            },
        },
    },
})
