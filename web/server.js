'use strict';
// Keel's web page and REST API. It listens inside this system only, unless
// KEEL_HOST says otherwise: reach it through an SSH tunnel. See README.

const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const auth = require('./auth');
const { routes, check, describe } = require('./api');
const { Problem } = require('./problem');

const PORT = Number(process.env.KEEL_PORT || 8410);
const HOST = process.env.KEEL_HOST || '127.0.0.1';
const COOKIE = 'keel';
const MAX_BODY = 64 * 1024;
// Names it answers to. This stops other web sites from reaching it by
// pointing a name of their own at it
const NAMES = new Set(['localhost', '127.0.0.1', ...(process.env.KEEL_NAMES || '').split(',').filter(Boolean)]);

const HEADERS = {
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'Content-Security-Policy': "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'",
};
const PUBLIC = path.join(__dirname, 'public');
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml' };
// Read once, so only these files can ever be asked for
const files = new Map(fs.readdirSync(PUBLIC).filter((name) => TYPES[path.extname(name)]).map((name) => [
  `/${name}`, { type: `${TYPES[path.extname(name)]}; charset=utf-8`, body: fs.readFileSync(path.join(PUBLIC, name)) }]));
files.set('/', files.get('/index.html'));

function send(res, status, body, more = {}) {
  const data = Buffer.from(JSON.stringify(body));
  res.writeHead(status, {
    ...HEADERS, 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': data.length, 'Cache-Control': 'no-store', ...more,
  });
  res.end(data);
}

async function readBody(req) {
  const parts = [];
  let size = 0;
  for await (const part of req) {
    size += part.length;
    if (size > MAX_BODY) throw new Problem(413, 'That is too long.');
    parts.push(part);
  }
  const sent = Buffer.concat(parts).toString('utf8');
  if (!sent) return {};
  // A plain form on another web site can't send this type
  if (!/^application\/json\b/i.test(req.headers['content-type'] || '')) {
    throw new Problem(415, 'Send JSON, with Content-Type: application/json.');
  }
  try {
    return JSON.parse(sent);
  } catch {
    throw new Problem(400, 'That isn\'t valid JSON.');
  }
}

function cookieOf(req) {
  for (const part of (req.headers.cookie || '').split(';')) {
    const [name, value] = part.trim().split('=');
    if (name === COOKIE) return value;
  }
  return '';
}

async function callerOf(req) {
  const [, token] = /^Bearer (\S+)$/i.exec(req.headers.authorization || '') || [];
  const user = await auth.whoIs(token || cookieOf(req));
  // A token isn't taken from a cookie, nor a cookie's from the header
  return user && (user.kind === 'T') === Boolean(token) ? user : null;
}

function mustBeAllowed(needs, user) {
  if (!user) throw new Problem(401, 'Sign in first.');
  if (needs === 'S' && user.kind !== 'S') throw new Problem(403, 'Do this on the web page, not with a token.');
  if (needs === 'U' && user.role === 'V') throw new Problem(403, 'You may look, but not change anything.');
  if (needs === 'A' && user.role !== 'A') throw new Problem(403, 'Only a Keel administrator may do this.');
}

async function api(req, res, url) {
  const wanted = url.pathname.slice('/api'.length);
  if (wanted === '/openapi.json' && req.method === 'GET') return send(res, 200, describe());

  const here = routes.filter((r) => r.pattern.test(wanted));
  if (!here.length) throw new Problem(404, 'There is nothing at that address.');
  const route = here.find((r) => r.method === req.method);
  if (!route) return send(res, 405, { message: 'That can\'t be done here.' }, { Allow: here.map((r) => r.method).join(', ') });

  // Browsers say where a request comes from. Others' pages may not ask
  const site = req.headers['sec-fetch-site'];
  if (site && site !== 'same-origin' && site !== 'none') throw new Problem(403, 'Not from another web site.');

  let user = null;
  if (route.needs) {
    user = await callerOf(req);
    mustBeAllowed(route.needs, user);
  }
  const query = Object.fromEntries(url.searchParams);
  for (const name of Object.keys(query)) {
    if (!Object.hasOwn(route.query, name)) throw new Problem(422, `There is no option called ${name.slice(0, 40)}.`);
    if (query[name].length > 40) throw new Problem(422, 'Search for something shorter.', name);
  }
  const sent = req.method === 'GET' ? {} : await readBody(req);
  const out = await route.run({
    user, query, params: route.pattern.exec(wanted).groups || {}, body: check(route.body || {}, sent),
  });

  if (route.cookie === 'start') {
    return send(res, 200, {}, {
      'Set-Cookie': `${COOKIE}=${out.secret}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${auth.SESSION_HOURS * 3600}`,
    });
  }
  if (route.cookie === 'end') {
    return send(res, 200, {}, { 'Set-Cookie': `${COOKIE}=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0` });
  }
  return send(res, route.made ? 201 : 200, out);
}

async function answer(req, res) {
  const host = (req.headers.host || '').replace(/:\d+$/, '').toLowerCase();
  if (!NAMES.has(host)) throw new Problem(421, 'Keel doesn\'t answer to that name.');
  const url = new URL(req.url, 'http://localhost');
  if (url.pathname.startsWith('/api/')) return api(req, res, url);

  const file = files.get(url.pathname);
  if (!file || !['GET', 'HEAD'].includes(req.method)) throw new Problem(404, 'There is no such page.');
  res.writeHead(200, { ...HEADERS, 'Content-Type': file.type, 'Content-Length': file.body.length, 'Cache-Control': 'no-cache' });
  return res.end(req.method === 'HEAD' ? undefined : file.body);
}

const server = http.createServer((req, res) => {
  answer(req, res).catch((error) => {
    if (res.headersSent) return res.destroy();
    if (error instanceof Problem) return send(res, error.status, { message: error.message, field: error.field });
    if (error instanceof TypeError && error.code === 'ERR_INVALID_URL') return send(res, 400, { message: 'That address isn\'t valid.' });
    // Details go to the log, not to the caller
    console.error(new Date().toISOString(), req.method, (req.url || '').split('?')[0], error);
    return send(res, 500, { message: 'Something went wrong. It is in Keel\'s log.' });
  });
});
server.requestTimeout = 30000;
server.on('error', (error) => {
  console.error(error.code === 'EADDRINUSE' ? `Port ${PORT} is in use. Set KEEL_PORT to another.` : error);
  process.exit(1);
});
server.listen(PORT, HOST, () => console.log(`${new Date().toISOString()} Keel is at http://${HOST}:${PORT}`));
for (const signal of ['SIGTERM', 'SIGINT']) process.on(signal, () => server.close(() => process.exit(0)));
