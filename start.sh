#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
OPENCODE_WEB_DIR="${OPENCODE_WEB_DIR:-${RUNNER_TEMP:-/tmp}/omgithub-web}"
BUILD_DIR="$PROJECT_DIR/dist"

run() {
  /usr/bin/time -p "$@"
}

[[ "$PORT" =~ ^[0-9]+$ ]] || { echo "PORT must be a number (got: $PORT)." >&2; exit 1; }

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    run npm ci --no-audit --no-fund
  else
    run npm install --no-audit --no-fund
  fi
  run npm run build --if-present
  if [[ ! -f "$BUILD_DIR/index.html" && -f "$PROJECT_DIR/index.html" ]]; then
    run mkdir -p "$BUILD_DIR"
    run cp -a "$PROJECT_DIR/index.html" "$BUILD_DIR/index.html"
  fi
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  BUILD_DIR="$PROJECT_DIR"
else
  # Keep a visibly useful deployment artifact instead of failing with a blank preview
  # when a checkout contains scripts and metadata but no application source yet.
  run mkdir -p "$BUILD_DIR"
  run cat > "$BUILD_DIR/index.html" <<'HTML'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#101a18">
  <title>PlayGround · project source missing</title>
  <style>
    :root{color-scheme:dark;font-family:Inter,ui-sans-serif,system-ui,-apple-system,"Segoe UI",sans-serif;background:#101a18;color:#f3f3e9}
    *{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;padding:24px;background:radial-gradient(ellipse at 50% 0%,#29453a 0,transparent 55%),#101a18}
    main{width:min(680px,100%);padding:clamp(28px,7vw,64px);border:1px solid #526c5c;border-radius:24px;background:#17231f;box-shadow:0 28px 90px #0008}
    .mark{color:#d5b66b;font-size:13px;letter-spacing:.18em;text-transform:uppercase;font-weight:700}h1{font-size:clamp(34px,7vw,60px);line-height:1;margin:22px 0 18px;letter-spacing:-.055em}p{color:#b6c2b8;line-height:1.7;font-size:16px}.note{margin-top:30px;padding:16px;border-left:3px solid #d5b66b;background:#202f29;color:#dce3d8;font-size:14px;line-height:1.6}
  </style>
</head>
<body><main><div class="mark">PlayGround · deployment preview</div><h1>Project source not found</h1><p>The preview server and static deployment are running, but this checkout contains no application entry point to build. Add an <code>index.html</code> or a supported Vite project, then restart the preview.</p><div class="note">This page is generated only as a build fallback. It does not represent the requested playable game.</div></main></body>
</html>
HTML
fi

[[ -f "$BUILD_DIR/index.html" ]] || { echo "Build did not produce $BUILD_DIR/index.html." >&2; exit 1; }

run node --input-type=module - "$PROJECT_DIR" "$BUILD_DIR" "$OPENCODE_WEB_DIR" <<'NODE'
import { mkdirSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
const [project, directory, metadataDir] = process.argv.slice(2).map(path => resolve(path))
if (!directory.startsWith(project + '/') && directory !== project) {
  throw new Error(`Built static directory must stay inside project: ${directory}`)
}
mkdirSync(metadataDir, { recursive: true })
writeFileSync(resolve(metadataDir, 'deployment-output.json'), JSON.stringify({ project, directory }, null, 2) + '\n')
NODE

export PORT BUILD_DIR
run node --input-type=module <<'NODE'
import { createReadStream, existsSync, statSync } from 'node:fs'
import { createServer } from 'node:http'
import { extname, join, resolve, sep } from 'node:path'

const root = resolve(process.env.BUILD_DIR)
const port = Number(process.env.PORT || 3000)
const mime = {
  '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
  '.webp': 'image/webp', '.ico': 'image/x-icon', '.glb': 'model/gltf-binary',
  '.wasm': 'application/wasm'
}
const server = createServer((req, res) => {
  let pathname
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname) }
  catch { res.writeHead(400).end('Bad request'); return }
  const candidate = resolve(root, `.${pathname}`)
  if (candidate !== root && !candidate.startsWith(root + sep)) {
    res.writeHead(403).end('Forbidden'); return
  }
  let file = candidate
  try {
    if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html')
    if (!existsSync(file) || !statSync(file).isFile()) {
      file = join(root, 'index.html')
      if (!existsSync(file)) { res.writeHead(404).end('Not found'); return }
    }
  } catch { res.writeHead(404).end('Not found'); return }
  res.writeHead(200, { 'Content-Type': mime[extname(file).toLowerCase()] || 'application/octet-stream', 'Cache-Control': 'no-cache' })
  if (req.method === 'HEAD') { res.end(); return }
  createReadStream(file).on('error', () => { if (!res.headersSent) res.writeHead(500); res.end('Read error') }).pipe(res)
})
server.listen(port, '0.0.0.0', () => console.log(`Serving ${root} on http://0.0.0.0:${port}`))
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)))
NODE
