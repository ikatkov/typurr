// Minimal static file server for the web demo (ES modules need http://, not file://).
// Usage: node tools/serve.mjs [port]   then open http://localhost:8500/demo/
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png', '.css': 'text/css', '.gif': 'image/gif' };

export function startServer(port = 0, extraRoots = {}, host = '127.0.0.1') {
  const server = http.createServer((req, res) => {
    let url = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    let root = ROOT;
    for (const [prefix, dir] of Object.entries(extraRoots)) {
      if (url.startsWith(prefix)) { root = dir; url = url.slice(prefix.length - 1); }
    }
    let file = path.join(root, url);
    if (!file.startsWith(root)) { res.writeHead(403).end(); return; }
    if (fs.existsSync(file) && fs.statSync(file).isDirectory()) file = path.join(file, 'index.html');
    fs.readFile(file, (err, data) => {
      if (err) { res.writeHead(404).end('not found'); return; }
      res.writeHead(200, { 'content-type': TYPES[path.extname(file)] || 'application/octet-stream', 'cache-control': 'no-store' });
      res.end(data);
    });
  });
  return new Promise((resolve) => server.listen(port, host, () => resolve(server)));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.argv[2] || 8500);
  const host = process.argv[3] || '0.0.0.0';
  startServer(port, {}, host).then(() => console.log(`Typurr demo: http://${host}:${port}/demo/`));
}
