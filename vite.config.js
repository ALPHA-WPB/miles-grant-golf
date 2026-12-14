import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import { readFileSync } from 'node:fs'
import { splitCourse } from './tools/course3d/split.mjs'
import { demReader } from './tools/course3d/dem_png.mjs'
import { appVersion } from './tools/version.mjs'
import { buildSeo } from './tools/seo/pages.mjs'

// 3D course data: public/course3d/course.json (the whole property) is cut into one file per hole
// (/course3d/hole/<n>.json) plus /course3d/index.json, so phones load only the hole being played.
function course3dPerHole() {
  let split = null
  const get = () => (split ??= splitCourse(JSON.parse(readFileSync('public/course3d/course.json', 'utf8')), demReader('public/course3d/dem')))
  return {
    name: 'course3d-per-hole',
    configureServer(server) {
      server.middlewares.use((req, res, next) => {
        const m = req.url?.match(/^\/course3d\/(?:index|hole\/(\d+))\.json/)
        if (!m) return next()
        split = null                               // re-read in dev, in case build.py just rewrote course.json
        const body = m[1] ? get().holes[m[1]] : get().index
        if (!body) { res.statusCode = 404; return res.end() }
        res.setHeader('Content-Type', 'application/json')
        res.end(JSON.stringify(body))
      })
    },
    generateBundle() {
      const { index, holes } = get()
      this.emitFile({ type: 'asset', fileName: 'course3d/index.json', source: JSON.stringify(index) })
      for (const [n, data] of Object.entries(holes))
        this.emitFile({ type: 'asset', fileName: `course3d/hole/${n}.json`, source: JSON.stringify(data) })
    },
  }
}

// https://vite.dev/config/
// Pages search engines can read (tools/seo/pages.mjs): /course/, /holes/1..18/, sitemap.xml, robots.txt
function seoPages() {
  return {
    name: 'seo-pages',
    generateBundle() {
      for (const f of buildSeo()) this.emitFile({ type: 'asset', fileName: f.fileName, source: f.source })
    },
  }
}

// The version shown in the app (tools/version.mjs): 3.<changes since the 3D course began>
const version = appVersion()

export default defineConfig({
  plugins: [react(), course3dPerHole(), seoPages()],
  define: {
    __APP_VERSION__: JSON.stringify(version.text),
    __APP_CHANGES__: JSON.stringify(version.changes),
  },
})
