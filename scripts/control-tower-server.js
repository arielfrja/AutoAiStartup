// TASK-C7-11 scope disposition: legacy fallback-only server (superseded by
// control-tower-server-hardened.js; deleted at dashboard retirement 3d).
// Deliberately NOT rewired to atomic-io here: this server never writes state,
// and every surviving writer (hardened server mutate path, sync adapter pull
// path) now persists via tmp+fsync+rename, so these lock-free static reads
// only ever observe a complete old or new file — never a torn write.
const http = require('http');
const fs = require('fs');
const path = require('path');

const ROOT = process.argv[2] || process.cwd();
const PORT = parseInt(process.env.PORT || process.argv[3] || '8080', 10);
const MIME = {
  '.html': 'text/html', '.js': 'application/javascript', '.mjs': 'application/javascript',
  '.css': 'text/css', '.json': 'application/json', '.md': 'text/markdown',
  '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp'
};

// Friendly aliases so the dashboard's HTTP fallback can fetch canonical files by short name.
// Always resolved inside ROOT (the path-traversal guard below still applies).
const ALIASES = {
  '/board.json': '.agile_system/board.json',
  '/telemetry.json': '.agile_system/telemetry.json',
  '/ceremony_state.json': '.agile_system/ceremony_state.json'
};

const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);

  // Dynamic: meetings log listing (FB-1785754877 — #/meetings white page).
  if (urlPath === '/meetings.json') {
    const mdir = path.join(ROOT, 'docs', 'meetings');
    fs.readdir(mdir, (err, files) => {
      if (err) { res.writeHead(404, { 'Content-Type': 'application/json' }); res.end('{"meetings":[]}'); return; }
      const items = (files || [])
        .filter(f => f.endsWith('.md') && !f.startsWith('_'))
        .sort().reverse()
        .map(f => ({ name: f, path: '/docs/meetings/' + encodeURIComponent(f) }));
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ meetings: items }));
    });
    return;
  }

  const resolved = ALIASES[urlPath] || (urlPath === '/' ? 'index.html' : urlPath);
  let filePath = path.join(ROOT, resolved);
  if (!filePath.startsWith(ROOT)) { res.writeHead(403); res.end('Forbidden'); return; }
  fs.stat(filePath, (err, st) => {
    if (!err && st.isDirectory()) filePath = path.join(filePath, 'index.html');
    fs.readFile(filePath, (err2, data) => {
      if (err2) { res.writeHead(404, { 'Content-Type': 'text/plain' }); res.end('Not found: ' + urlPath); return; }
      res.writeHead(200, { 'Content-Type': MIME[path.extname(filePath)] || 'application/octet-stream' });
      res.end(data);
    });
  });
});

server.on('error', (e) => {
  if (e.code === 'EADDRINUSE') { console.log('already-running'); process.exit(0); }
  console.error('Server error:', e.message);
  process.exit(1);
});

server.listen(PORT, '127.0.0.1', () => {
  console.log('Serving ' + ROOT + ' at http://localhost:' + PORT + '/dashboard');
});
