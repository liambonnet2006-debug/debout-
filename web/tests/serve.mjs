// Serveur local qui imite Netlify (_redirects en 200, _headers) et expose
// /rest/v1/rpc/get_invite_preview en exécutant la VRAIE fonction SQL (rôle anon) via psql.
// Usage : node serve.mjs <dist> <port>   (variables PG* pour psql)
import { createServer } from 'node:http';
import { readFileSync, existsSync, statSync } from 'node:fs';
import { join, extname } from 'node:path';
import { execFileSync } from 'node:child_process';

const [dist, port] = [process.argv[2], Number(process.argv[3] || 8787)];
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.json': 'application/json' };

const rewrites = readFileSync(join(dist, '_redirects'), 'utf8').split('\n')
  .map((l) => l.trim()).filter((l) => l && !l.startsWith('#'))
  .map((l) => l.split(/\s+/)).map(([from, to]) => ({ prefix: from.replace(/\*$/, ''), exact: !from.endsWith('*'), to }));

const headerRules = [];
let current = null;
for (const line of readFileSync(join(dist, '_headers'), 'utf8').split('\n')) {
  if (!line.trim()) continue;
  if (!line.startsWith(' ')) { current = { path: line.trim(), headers: {} }; headerRules.push(current); }
  else { const i = line.indexOf(':'); current.headers[line.slice(0, i).trim()] = line.slice(i + 1).trim(); }
}
const headersFor = (p) => Object.assign({}, ...headerRules
  .filter((r) => r.path === p || (r.path.endsWith('*') && p.startsWith(r.path.slice(0, -1)))).map((r) => r.headers));

function previewSQL(code) {
  // -c n'interpole pas les variables psql : la requête passe par l'entrée standard.
  const out = execFileSync('psql', ['-X', '-At', '-q', '-v', 'ON_ERROR_STOP=1', '-v', `code=${code}`],
    { encoding: 'utf8', input: "set role anon;\nselect public.get_invite_preview(:'code');\n" });
  return out.trim().split('\n').pop();
}

createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  if (url.pathname === '/rest/v1/rpc/get_invite_preview') {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'apikey, authorization, content-type');
    if (req.method === 'OPTIONS') { res.writeHead(204).end(); return; }
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      try {
        const json = previewSQL(String(JSON.parse(body).p_code ?? ''));
        res.writeHead(200, { 'Content-Type': 'application/json' }).end(json);
      } catch (e) { res.writeHead(400).end(JSON.stringify({ message: String(e.message) })); }
    });
    return;
  }
  let path = url.pathname;
  const rule = rewrites.find((r) => (r.exact ? path === r.prefix : path.startsWith(r.prefix)));
  let file = join(dist, rule ? rule.to : path);
  if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html');
  if (!existsSync(file)) { res.writeHead(404).end('not found'); return; }
  const type = path.startsWith('/.well-known/') ? 'application/octet-stream' : (types[extname(file)] || 'application/octet-stream');
  res.writeHead(200, { 'Content-Type': type, ...headersFor(path) }).end(readFileSync(file));
}).listen(port, '127.0.0.1', () => console.log(`http://127.0.0.1:${port}`));
