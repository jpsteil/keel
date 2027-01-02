'use strict';
// Tries the whole API against the real Db2 and RPG on IBM i:
//   node test/live.js [folder to save sample answers in]
// with KEEL_LIB set, if the library with Keel's programs isn't KEEL.
// It runs its own server on another port, as temporary Keel users and roles
// that it removes at the end. The orders it makes stay, with Ref "API TEST".

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const db = require('../db');
const { routes, LISTS } = require('../api');

const PORT = 8411;
const base = `http://127.0.0.1:${PORT}`;
const random = () => crypto.randomBytes(12).toString('hex');
const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');
let passed = 0;
let failed = 0;

function ok(what, good, got) {
  if (good) passed += 1;
  else { failed += 1; console.log(`FAILED  ${what}: ${JSON.stringify(got)?.slice(0, 400)}`); }
}

async function call(who, method, where, body, headers = {}) {
  const res = await fetch(base + where, {
    method, body: body === undefined ? undefined : JSON.stringify(body),
    headers: { ...(body !== undefined && { 'Content-Type': 'application/json' }), ...who, ...headers },
  });
  const cookie = (res.headers.get('set-cookie') || '').split(';')[0];
  return { status: res.status, body: await res.json(), cookie };
}

// A user who has signed in the way real ones do: a code, then a password
async function newUser(...roles) {
  const username = `test.${random().slice(0, 10)}`;
  await db.change('INSERT INTO KLUSER (USERNAME, NAME, CHANGEDBY) VALUES (?, ?, ?)', [username, 'API test', 'api test']);
  const [{ id }] = await db.query('SELECT ID FROM KLUSER WHERE USERNAME = ?', [username]);
  const user = { id: Number(id), username, password: random() };
  made.push(user);
  for (const role of roles) await db.change('INSERT INTO KLUSERRL (USERID, ROLEID) SELECT CAST(? AS INTEGER), ID FROM KLROLE WHERE NAME = ?', [user.id, role]);
  const code = random().slice(0, 12).toUpperCase();
  await db.change('INSERT INTO KLWEBPW (USERID, CODEHASH, CODEUNTIL) VALUES (?, ?, CURRENT TIMESTAMP + 1 HOUR)', [user.id, sha256(code).toUpperCase()]);
  const bad = await call({}, 'POST', '/api/password', { username, code: 'WRONGCODE234', password: user.password });
  ok('wrong code refused', bad.status === 401 && bad.body.field === 'code', bad);
  const short = await call({}, 'POST', '/api/password', { username, code, password: 'short' });
  ok('short password refused', short.status === 422, short);
  const set = await call({}, 'POST', '/api/password', { username, code: code.replace(/(....)/, '$1-').toLowerCase(), password: user.password });
  ok('code sets password', set.status === 200 && set.cookie, set.body);
  const again = await call({}, 'POST', '/api/password', { username, code, password: user.password });
  ok('code works once', again.status === 401, again);
  const signedIn = await call({}, 'POST', '/api/session', { username, password: user.password });
  ok('sign in', signedIn.status === 200 && signedIn.cookie, signedIn.body);
  user.auth = { Cookie: signedIn.cookie };
  return user;
}
// The same person in the second company, with the same password, and this role
// there. They sign in again, which lets them into both
async function join(user, role) {
  await db.within(second.library, async () => {
    await db.change('INSERT INTO KLUSER (USERNAME, NAME, CHANGEDBY) VALUES (?, ?, ?)', [user.username, 'API test', 'api test']);
    user.there = Number((await db.query('SELECT ID FROM KLUSER WHERE USERNAME = ?', [user.username]))[0].id);
    await db.change('INSERT INTO KLUSERRL (USERID, ROLEID) SELECT CAST(? AS INTEGER), ID FROM KLROLE WHERE NAME = ?', [user.there, role]);
  });
  const [{ pwhash }] = await db.query('SELECT PWHASH FROM KLWEBPW WHERE USERID = ?', [user.id]);
  await db.within(second.library, () => db.change('INSERT INTO KLWEBPW (USERID, PWHASH) VALUES (?, ?)', [user.there, pwhash]));
  user.auth = { Cookie: (await call({}, 'POST', '/api/session', { username: user.username, password: user.password })).cookie };
}
// A browser gets a new cookie for the company it goes to
async function enter(user, company) {
  const went = await call(user.auth, 'PUT', '/api/session', { company });
  if (went.status === 200) user.auth = { Cookie: went.cookie };
  return went;
}
const made = [];
// The companies to try: everything in the first, and more if there's a second
let home;
let second;
const madeRoles = [];

async function main() {
  const server = spawn(process.execPath, [path.join(__dirname, '..', 'server.js')], { env: { ...process.env, KEEL_PORT: String(PORT) }, stdio: ['ignore', 'pipe', 'inherit'] });
  try {
    await new Promise((resolve, reject) => { server.stdout.once('data', resolve); server.once('exit', () => reject(new Error('The server did not start'))); });
    await tests();
  } finally {
    server.kill();
    for (const { username } of made) {
      for (const { library } of [home, second].filter(Boolean)) {
        await db.within(library, async () => {
          const [there] = await db.query("SELECT ID FROM KLUSER WHERE USERNAME = ? AND CHANGEDBY = 'api test'", [username]);
          if (!there) return;
          const id = Number(there.id);
          await db.change('DELETE FROM KLUSERRL WHERE USERID = ?', [id]);
          await db.change('DELETE FROM KLNOTETO WHERE USERID = ? OR NOTEID IN (SELECT ID FROM KLNOTE WHERE USERID = ?)', [id, id]);
          await db.change('DELETE FROM KLNOTE WHERE USERID = ?', [id]);
          for (const table of ['KLSESS', 'KLFAV', 'KLWEBPW']) await db.change(`DELETE FROM ${table} WHERE USERID = ?`, [id]);
          await db.change('DELETE FROM KLUSER WHERE ID = ?', [id]);
        });
      }
    }
    for (const id of madeRoles) await db.change("DELETE FROM KLROLE WHERE ID = ? AND NAME LIKE 'test.%'", [id]);
  }
  console.log(`${passed} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
}

// The lists of the web page: all that views.js offers works, and nobody can
// find out an amount they may not see by searching for it
async function lists(admin, looker, amountsIn) {
  const { VIEWS } = await import('../public/views.js');
  const ask = (who, name, query = {}) => call(who, 'GET', `/api/lists/${name}?${new URLSearchParams(Object.entries(query).map(([k, v]) => [k, typeof v === 'string' ? v : JSON.stringify(v)]))}`);
  ok('a view for every list', Object.keys(VIEWS).sort().join() === Object.keys(LISTS).sort().join());
  for (const [name, view] of Object.entries(VIEWS)) {
    const whole = (await ask(admin, name)).body;
    ok(`list ${name}`, whole.count >= 0 && whole.rows.length <= 80 && whole.rows.length === Math.min(80, whole.count), whole);
    const first = whole.rows[0] || {};
    const columns = view.columns.map((c) => (Array.isArray(c) ? c[0] : c));
    ok(`columns of ${name}`, !whole.count || columns.every((c) => first[c] !== undefined), columns.filter((c) => first[c] === undefined));
    for (const [field, f] of Object.entries(view.fields)) {
      const value = { text: 'a', number: 1, date: me(), choice: Object.keys(f.options || {})[0] }[f.type];
      const good = await ask(admin, name, { where: [[[field, 'is', value]]], ...(!f.only && { sort: `-${field}` }) });
      ok(`${name} by ${field}`, good.status === 200, good.body);
      const hidden = Object.hasOwn(LISTS[name].hide || {}, field);
      ok(`${name}.${field} says who may see it`, hidden === Boolean(f.needs) && (!hidden || LISTS[name].hide[field] === f.needs), f.needs);
      if (!hidden) continue;
      for (const query of [{ where: [[[field, 'gt', 1]]] }, { sort: field }, { group: field }, { where: [[[view.search[0], 'has', 'a'], [field, 'is', 1]]] }]) {
        const got = await ask(looker, name, query);
        ok(`hidden ${name}.${field} ${Object.keys(query)}`, got.status === 403, got.body);
      }
    }
    if (!LISTS[name].needs.includes('admin')) {
      const seen = await ask(looker, name);
      ok(`no amounts in list ${name}`, seen.status === 200 && seen.body.count >= 0 && seen.body.rows.length === Math.min(80, seen.body.count) && amountsIn(seen.body).length === 0 && Object.keys(seen.body.sums).every((k) => !LISTS[name].hide?.[k]), seen.body.sums);
      const some = await ask(looker, name, { group: view.groups[0] });
      ok(`no amounts in groups of ${name}`, some.status === 200 && amountsIn(some.body).length === 0, some.body);
    }
    for (const filter of view.filters.flat()) ok(`${name}: ${filter.label}`, (await ask(admin, name, { where: [filter.where] })).status === 200);
    for (const group of view.groups.flatMap((g) => (view.fields[g].type === 'date' ? ['year', 'quarter', 'month', 'day'].map((part) => `${g}:${part}`) : [g]))) {
      const { groups } = (await ask(admin, name, { group })).body;
      ok(`${name} grouped by ${group}`, groups && (groups.length === 500 || groups.reduce((sum, g) => sum + g.count, 0) === whole.count), groups);
      if (groups?.length) ok(`one group of ${group}`, (await ask(admin, name, { where: groups[0].where })).body.count === groups[0].count, groups[0]);
    }
  }
  // Pages, totals and order
  const all = (await ask(admin, 'orders', { most: '500' })).body;
  const second = (await ask(admin, 'orders', { most: '3', skip: '3' })).body;
  ok('second page', second.rows.map((o) => o.id).join() === all.rows.slice(3, 6).map((o) => o.id).join() && second.count === all.count);
  if (all.count <= 500) ok('sum of all', Math.abs(all.sums.total - all.rows.reduce((sum, o) => sum + o.total, 0)) < 0.005, all.sums);
  const byTotal = (await ask(admin, 'orders', { sort: '-total' })).body.rows.map((o) => o.total);
  ok('sorted by total', byTotal.every((n, i) => !i || n <= byTotal[i - 1]));
  const count = async (where) => (await ask(admin, 'orders', { where })).body.count;
  ok('any and all', await count([[['status', 'is', 'S'], ['status', 'is', 'X']]]) === await count([[['status', 'is', 'S']]]) + await count([[['status', 'is', 'X']]]) && await count([[['status', 'is', 'S']], [['status', 'is', 'X']]]) === 0);
  ok('archived only when asked', all.rows.every((o) => o.active === 'Y') && (await ask(admin, 'orders', { where: [[['active', 'is', 'N']]] })).body.rows.every((o) => o.active === 'N'));
  // What is typed is only ever looked for
  ok('no SQL in a value', await count([[['custname', 'has', "' OR 1=1 --"]]]) === 0 && await count([[['custname', 'has', '%']]]) === 0);
  for (const where of ['x', '{}', '[1]', '[[]]', '[[["id"]]]', [[['id', 'is', '1 OR 1=1']]], [[['id', '= 1 OR', 1]]], [[['nope', 'is', 1]]], [[['constructor', 'is', 1]]], [[['status', 'is', 5]]], [[['date', 'in', "2026' OR '1"]]], [[['date', 'in', '2026-13']]], [[['status', 'constructor', 'S']]],
    [Array(41).fill(['id', 'is', 1])]]) {
    ok(`refused: ${JSON.stringify(where).slice(0, 50)}`, (await ask(admin, 'orders', { where })).status === 422);
  }
  for (const query of [{ sort: 'id; DROP' }, { sort: 'X.ID' }, { group: 'date:week' }, { group: 'id:month' }, { most: '501' }, { most: '-1' }, { skip: 'x' }, { nope: '1' }]) ok(`refused: ${JSON.stringify(query)}`, (await ask(admin, 'orders', query)).status === 422);
}
const me = () => new Date().toISOString().slice(0, 10);

// The MCP server, spoken to the way both new and older clients do
async function mcp(admin, viewer, tokens, day, vendor, lamp) {
  const P = 'io.modelcontextprotocol/';
  let n = 0;
  const raw = (token, message, headers = {}) => call({ Authorization: `Bearer ${token}` }, 'POST', '/mcp', message, headers);
  const ask = (method, params = {}, { token = tokens.admin, version = '2026-07-28', headers = {} } = {}) => raw(token,
    { jsonrpc: '2.0', id: (n += 1), method, params: { ...params, _meta: { [`${P}protocolVersion`]: version, [`${P}clientCapabilities`]: {} } } },
    { 'MCP-Protocol-Version': version, 'Mcp-Method': method, ...(params.name && { 'Mcp-Name': params.name }), ...headers });
  const use = async (name, args = {}, more) => {
    const { body } = await ask('tools/call', { name, arguments: args }, more);
    const text = body.result?.content[0].text;
    return body.result?.isError ? { error: text } : text ? JSON.parse(text) : body;
  };
  const good = async (name, args, test, more) => {
    const got = await use(name, args, more);
    ok(`mcp ${name} ${JSON.stringify(args).slice(0, 60)}`, !got.error && test(got), got);
    return got;
  };
  const refused = async (name, args, words, more) => {
    const got = await use(name, args, more);
    ok(`mcp ${name} refused: ${words}`, got.error && got.error.includes(words), got);
  };

  // Who gets in
  ok('mcp needs a token', (await call({}, 'POST', '/mcp', {})).status === 401);
  ok('mcp takes no cookie', (await call(admin.auth, 'POST', '/mcp', {})).status === 401);
  ok('mcp not from web sites', (await raw(tokens.admin, {}, { Origin: 'https://evil.example' })).status === 403);
  ok('mcp only POST', (await call({}, 'GET', '/mcp')).status === 405);

  // The protocol, new and old
  const found = (await ask('server/discover')).body.result;
  ok('discover', found.supportedVersions[0] === '2026-07-28' && found.resultType === 'complete' && found.ttlMs > 0 && found._meta[`${P}serverInfo`].name === 'keel', found);
  const future = await ask('tools/list', {}, { version: '2099-01-01' });
  ok('unknown version', future.status === 400 && future.body.error.code === -32022, future);
  const wrong = await ask('tools/list', {}, { headers: { 'Mcp-Method': 'tools/call' } });
  ok('header differs', wrong.status === 400 && wrong.body.error.code === -32020, wrong);
  const none = await ask('resources/list');
  ok('unknown method', none.status === 404 && none.body.error.code === -32601, none);
  ok('batch refused', (await raw(tokens.admin, [])).body.error.code === -32600);
  const hello = await raw(tokens.admin, { jsonrpc: '2.0', id: 'a', method: 'initialize', params: { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 't', version: '1' } } });
  ok('initialize', hello.body.id === 'a' && hello.body.result.protocolVersion === '2025-06-18', hello);
  const told = await fetch(`${base}/mcp`, { method: 'POST', headers: { Authorization: `Bearer ${tokens.admin}`, 'Content-Type': 'application/json' }, body: '{"jsonrpc":"2.0","method":"notifications/initialized"}' });
  ok('initialized', told.status === 202 && (await told.text()) === '', told.status);
  const old = await raw(tokens.admin, { jsonrpc: '2.0', id: 2, method: 'tools/list' }, { 'MCP-Protocol-Version': '2025-06-18' });
  const list = (await ask('tools/list')).body.result.tools;
  ok('old and new list the same', JSON.stringify(old.body.result.tools) === JSON.stringify(list), old);
  ok('tools well formed', list.length > 25 && list.every((t) => /^[a-z_]+$/.test(t.name) && t.description.length < 400 && t.inputSchema.type === 'object'
    && (t.inputSchema.required || []).every((name) => t.inputSchema.properties[name])), list.map((t) => t.name));
  ok('no tools for users or codes', !list.some((t) => /user|code|token|password/.test(t.name)));

  // A viewer sees and does only what they may
  const asViewer = { token: tokens.viewer };
  const seen = (await ask('tools/list', {}, asViewer)).body.result.tools.map((t) => t.name);
  ok('viewer\'s tools', seen.join() === 'overview,find,get,settings,notes,notes_for_me,convert', seen);
  await good('find', { what: 'items' }, (r) => r.rows.length > 3, asViewer);
  for (const [name, args] of [['add_customer', { name: 'No' }], ['change_customer', { id: 1, name: 'No' }], ['ship_order', { id: 1, date: day }]]) {
    await refused(name, args, 'roles don\'t let you', asViewer);
  }

  // Looking
  await good('overview', {}, (r) => r.you.username === admin.username && r.you.today === day && r.stockvalue > 0);
  for (const what of ['customers', 'vendors', 'items', 'units', 'orders', 'shipments', 'invoices', 'receivables', 'purchase_orders', 'receipts', 'bills', 'payables', 'work_orders', 'accounts', 'journal_entries', 'trial_balance']) {
    await good('find', { what, limit: 2 }, (r) => r.rows.length > 0 && r.rows.length <= 2 && typeof r.more === 'boolean');
  }
  await good('find', { what: 'items', search: 'lamp' }, (r) => r.rows.length === 1 && r.rows[0].sku === 'LAMP-DESK');
  await refused('find', { what: 'items', status: 'O' }, 'can\'t be narrowed');
  await refused('find', { what: 'users' }, 'what must be');
  await refused('find', { what: '__proto__' }, 'what must be');
  await refused('get', { what: 'order', id: 999999 }, 'There is no order');
  await refused('get', { what: 'order', id: '1 OR 1=1' }, 'id must be');
  await good('get', { what: 'item_parts', id: lamp.id }, (r) => Array.isArray(r.rows));
  await good('get', { what: 'account', id: 1000 }, (r) => r.name === 'Cash');

  // Changing one field keeps the others
  const c = await good('add_customer', { name: 'MCP test', city: 'Fargo', creditlim: 500, taxrate: 5 }, (r) => r.id > 0);
  await good('change_customer', { id: c.id, phone: '555-0100' }, (r) => r.phone === '555-0100' && r.city === 'Fargo' && r.creditlim === 500 && r.taxrate === 5);
  await refused('change_customer', { id: c.id }, 'Say what to change');
  await refused('change_customer', { id: c.id, nmae: 'x' }, 'no field called nmae');

  // Buy and sell, by item
  const po = await good('add_purchase_order', { vendid: vendor.id, date: day, ref: 'API TEST', lines: [{ sku: 'LAMP-DESK', qty: 3, cost: 21.5 }, { sku: 'SCREW-BOX', qty: 5, cost: 4.9 }] }, (r) => r.total === 89);
  await refused('receive_goods', { id: po.id, date: day, lines: [{ sku: 'VARNISH', qty: 1 }] }, 'isn\'t on this order');
  await refused('receive_goods', { id: po.id, date: day, lines: [{ sku: 'SCREW-BOX', qty: 9 }] }, 'line2');
  await good('receive_goods', { id: po.id, date: day, ref: 'API TEST', lines: [{ sku: 'screw-box', qty: 2 }] }, (r) => r.goods === 9.8 && r.lines.length === 1);
  const rest = await good('receive_goods', { id: po.id, date: day, ref: 'API TEST' }, (r) => r.goods === 79.2);
  const bill = await good('enter_bill', { id: rest.id, ref: `MCP ${random().slice(0, 8)}`, date: day, goods: 79.2 }, (r) => r.total === 79.2);
  await good('pay_bill', { id: bill.id, date: day, amount: 79.2, ref: 'API TEST' }, (r) => r.paid === 79.2);
  const order = await good('add_order', { custid: c.id, date: day, ref: 'API TEST', lines: [{ sku: 'LAMP-DESK', qty: 2, price: 45 }, { sku: 'LAMP-DESK', qty: 1, price: 40 }] }, (r) => r.total === 130 && r.status === 'O');
  await good('change_order', { id: order.id, ref: 'API TEST 2' }, (r) => r.ref === 'API TEST 2' && r.total === 130 && r.lines.length === 2);
  await refused('add_order', { custid: c.id, date: day }, 'at least one line');
  const part = await good('ship_order', { id: order.id, date: day, lines: [{ sku: 'LAMP-DESK', qty: 2.5 }] }, (r) => r.lines.map((l) => l.qty).join() === '2,0.5');
  const ship = await good('ship_order', { id: order.id, date: day }, (r) => r.lines.length === 1 && r.lines[0].qty === 0.5);
  const invoice = await good('invoice_shipment', { id: ship.id, date: day }, (r) => r.total === 21);
  await refused('take_payment', { id: invoice.id, date: day, amount: 22 }, 'amount');
  await good('take_payment', { id: invoice.id, date: day, amount: 21, ref: 'API TEST' }, (r) => r.paid === 21);
  await refused('set_parts', { id: lamp.id }, 'at least one line');
  const work = await good('add_work_order', { sku: 'BENCH-OAK', qty: 1, date: day }, (r) => r.status === 'O');
  await good('cancel_work_order', { id: work.id }, (r) => r.status === 'X');
  const entry = await good('post_journal_entry', { date: day, descr: 'API test', lines: [{ acctno: 6300, debit: 1 }, { acctno: 1000, credit: 1 }] }, (r) => r.total === 1);
  await good('reverse_journal_entry', { id: entry.id, date: day }, (r) => r.reverses === entry.id);
  await refused('change_customer', { id: c.id, active: 'N' }, 'Use archive');
  await good('get', { what: 'picking_list', id: await openOrder(admin, c.id, day) }, (r) => r.lines[0].leftqty === 1 && r.lines[0].price === undefined);
  await good('settings', {}, (r) => r.accounts.length === 14 && r.library === db.library());

  // Credit, void and archive
  await refused('credit_invoice', { id: invoice.id, kind: 'C', date: day, reason: 'API test', goods: 500 }, 'goods');
  await good('credit_invoice', { id: invoice.id, kind: 'C', date: day, reason: 'API test', goods: 5 }, (r) => r.credited === 5.25 && r.paid === 15.75 && r.owed === 0 && r.credits[0].refund === 5.25);
  await good('archive', { what: 'invoice', id: invoice.id }, (r) => r.active === 'N');
  await refused('archive', { what: 'invoice', id: invoice.id }, 'archived already');
  await good('find', { what: 'invoices', archived: 'Y' }, (r) => r.rows.some((row) => row.id === invoice.id));
  await good('archive', { what: 'invoice', id: invoice.id, bring_back: true }, (r) => r.active === 'Y');
  await refused('archive', { what: 'users', id: 1 }, 'what must be');
  const other = await good('invoice_shipment', { id: part.id, date: day }, (r) => r.total === 115.5);
  await good('credit_invoice', { id: other.id, kind: 'V', date: day, reason: 'API test', restock: 'Y' }, (r) => r.owed === 0 && r.credited === 115.5);
  await refused('archive', { what: 'customer', id: c.id }, 'open orders');
  await call(admin.auth, 'POST', `/api/orders/${opened[0]}/cancel`);
  await good('archive', { what: 'customer', id: c.id }, (r) => r.active === 'N');
}

// An open order for one lamp, to look at and then cancel
const opened = [];
async function openOrder(who, custid, day) {
  const { body } = await call(who.auth, 'POST', '/api/orders', { custid, date: day, ref: 'API TEST', lines: [{ sku: 'LAMP-DESK', qty: 1, price: 45 }] });
  opened.push(body.id);
  return body.id;
}

const MONEY = new Set('price cost value total freight goods tax paid credited owed amount refund creditlim balance debit credit unitcost notdue to30 to60 over60 cash owedtous owedtouslate weowe weowelate stockvalue'.split(' '));
function amountsIn(value) {
  if (Array.isArray(value)) return value.flatMap(amountsIn);
  if (value === null || typeof value !== 'object') return [];
  return Object.entries(value).flatMap(([name, v]) => [...(MONEY.has(name) ? [name] : []), ...amountsIn(v)]);
}

// Units of measure: everything is counted in one unit, and typed in any
async function units(admin, tokens, day, vendor, cid) {
  const A = admin.auth;
  const api = async (method, where, body, who = A) => call(who, method, `/api${where}`, body);
  const good = async (what, asked, test) => {
    const got = await asked;
    ok(`units: ${what}`, got.status < 300 && test(got.body), got);
    return got.body;
  };
  const refused = async (what, asked, field, words) => {
    const got = await asked;
    ok(`units: ${what} refused`, got.status === 422 && got.body.field === field && got.body.message.includes(words), got);
  };
  const tool = async (name, args) => {
    const { body } = await call({ Authorization: `Bearer ${tokens.admin}` }, 'POST', '/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } });
    const { isError, content: [{ text }] } = body.result;
    return isError ? { status: 422, body: { message: text, field: '' } } : { status: 200, body: JSON.parse(text) };
  };
  const onhand = async (id) => (await api('GET', `/items/${id}`)).body.onhand;

  // The list
  const code = random().slice(0, 6).toUpperCase().replace(/^\d/, 'X');
  await good('searched', api('GET', '/units?search=doz'), (r) => r.some((u) => u.code === 'DOZ' && u.factor === 12 && u.kind === 'C'));
  const made = await good('added', api('POST', '/units', { code: code.toLowerCase(), name: 'API test', kind: 'L', factor: '2.5' }), (r) => r.code === code && r.factor === 2.5 && r.active === 'Y');
  await refused('the same code', api('POST', '/units', { code, name: 'API test', kind: 'P' }), 'code', code);
  await refused('a pack with a size', api('POST', '/units', { code: 'NOPE', name: 'x', kind: 'P', factor: 2 }), 'factor', 'pack');
  await refused('no size', api('POST', '/units', { code: 'NOPE', name: 'x', kind: 'W' }), 'factor', 'above 0');
  const { id: unitId, changedby: _, ...unit } = made;
  const other = await good('changed', api('PUT', `/units/${unitId}`, { ...unit, factor: 3 }), (r) => r.factor === 3);
  await refused('an old copy', api('PUT', `/units/${unitId}`, { ...unit, factor: 4 }), '', 'Someone else');
  const none = await api('POST', '/units', { code: 'NOPE', name: 'x' }, { Authorization: `Bearer ${tokens.viewer}` });
  ok('units: viewer adds none', none.status === 403, none);

  // What an item converts to
  const sku = `UNIT-${code}`;
  await refused('an item in no such unit', api('POST', '/items', { sku, name: 'API test', unit: 'NOSUCH', price: 4 }), 'unit', 'NOSUCH');
  await refused('sold in what it has none of', api('POST', '/items', { sku, name: 'API test', unit: 'EA', sellunit: 'BOX', price: 4 }), 'sellunit', 'BOX');
  const item = await good('item added', api('POST', '/items', { sku, name: 'API test', unit: 'ea', price: 4 }), (r) => r.unit === 'EA' && r.sellunit === '');
  const set = (lines, id = item.id) => api('PUT', `/items/${id}/units`, { lines });
  await refused('its own unit', set([{ unit: 'EA', stockqty: 1 }]), 'line1', 'kept in');
  await refused('one of the same kind', set([{ unit: 'BOX', stockqty: 12 }, { unit: 'DOZ', stockqty: 12 }]), 'line2', 'by themselves');
  await refused('one twice', set([{ unit: 'BOX', stockqty: 12 }, { unit: 'box', stockqty: 10 }]), 'line2', 'twice');
  await refused('nothing in it', set([{ unit: 'BOX' }]), 'line1', 'above 0');
  await refused('a second length', set([{ unit: 'FT', stockqty: 2 }, { unit: 'IN', stockqty: 1 }]), 'line2', 'FT');
  await good('conversions set', set([{ unit: 'box', stockqty: 12 }, { unit: 'KG', unitqty: 3, stockqty: 10 }]), (r) => r.lines.length === 2 && r.usable[0].unit === 'EA' && r.usable[0].stockqty === 1
    && r.usable.find((u) => u.unit === 'BOX').stockqty === 12 && r.usable.find((u) => u.unit === 'KG').stockqty === 3.333333 && r.usable.some((u) => u.unit === 'LB') && !r.usable.some((u) => u.unit === 'FT'));
  await good('for several items', api('GET', `/units/usable?items=${item.id}`), (r) => r.find((u) => u.unit === 'BOX').stockqty === 12 && r[0].stockunit === 'EA');
  await refused('no list of items', api('GET', '/units/usable?items=1;2'), 'items', 'comma');
  const convert = (qty, from, to) => api('GET', `/items/${item.id}/convert?${new URLSearchParams({ qty, from, to })}`);
  for (const [qty, from, to, result] of [['2', 'BOX', 'EA', 24], ['30', '', 'box', 2.5], ['5', 'DOZ', 'BOX', 5], ['3', 'KG', '', 10], ['3000', 'G', 'EA', 10], ['1', 'EA', 'EA', 1], ['-1', 'BOX', 'EA', -12], ['1', 'EA', 'DOZ', 0.083333]]) {
    await good(`${qty} ${from} to ${to}`, convert(qty, from, to), (r) => r.result === result);
  }
  await refused('a length', convert('1', 'FT', 'EA'), 'from', 'can\'t be counted in FT');
  await refused('nothing to convert', convert('', 'BOX', 'EA'), 'qty', 'missing');
  const { id: __, changedby: ___, ...now } = item;
  const body = Object.fromEntries(['sku', 'name', 'unit', 'type', 'price', 'reorder', 'active', 'changed'].map((k) => [k, now[k]]));
  const sold = await good('sold and bought in others', api('PUT', `/items/${item.id}`, { ...body, sellunit: 'box', buyunit: 'DOZ' }), (r) => r.sellunit === 'BOX' && r.buyunit === 'DOZ');
  await refused('away with what it is sold in', set([]), '', 'BOX');

  // Stock, buying and selling
  await good('received by the box', api('POST', `/items/${item.id}/stock`, { kind: 'R', qty: 2, unit: 'BOX', unitcost: 24, date: day, ref: 'API TEST' }), (r) => r.onhand === 24 && r.cost === 2 && r.value === 48);
  await refused('its unit changed', api('PUT', `/items/${item.id}`, { ...body, unit: 'KG', changed: sold.changed }), 'unit', 'already counted in EA');
  await refused('received by the foot', api('POST', `/items/${item.id}/stock`, { kind: 'R', qty: 2, unit: 'FT', date: day }), 'unit', 'FT');
  const po = await good('bought by the dozen', api('POST', '/purchase-orders', { vendid: vendor.id, date: day, ref: 'API TEST', lines: [{ sku, qty: 3, unit: 'doz', cost: 30 }] }), (r) => r.total === 90 && r.lines[0].unit === 'DOZ' && r.lines[0].qty === 3);
  await good('1 of 3 dozen came', api('POST', `/purchase-orders/${po.id}/receive`, { date: day, ref: 'API TEST', lines: [{ qty: 1 }] }), (r) => r.goods === 30 && r.lines[0].unit === 'DOZ' && r.lines[0].qty === 1);
  ok('units: 12 more', await onhand(item.id) === 36);
  await good('the rest, through MCP', tool('receive_goods', { id: po.id, date: day, ref: 'API TEST', lines: [{ sku, qty: 2, unit: 'DOZ' }] }), (r) => r.goods === 60);
  await good('all there, at the average', api('GET', `/items/${item.id}`), (r) => r.onhand === 60 && r.value === 138 && r.cost === 2.3);
  await refused('ordered by the foot', api('POST', '/orders', { custid: cid, date: day, lines: [{ sku, qty: 1, unit: 'EA', price: 4 }, { sku, qty: 1, unit: 'FT', price: 4 }] }), 'line2', 'FT');
  const order = await good('sold by the box and one by one', api('POST', '/orders', { custid: cid, date: day, ref: 'API TEST', lines: [{ sku, qty: 2, unit: 'BOX', price: 40 }, { sku, qty: 6, price: 4 }] }), (r) => r.total === 104 && r.lines.map((l) => l.unit).join() === 'BOX,EA');
  await good('conversion changed', set([{ unit: 'BOX', stockqty: 10 }, { unit: 'KG', unitqty: 3, stockqty: 10 }]), (r) => r.usable.find((u) => u.unit === 'BOX').stockqty === 10);
  await good('the order keeps its own', api('GET', `/orders/${order.id}/picking`), (r) => r.lines[0].leftqty === 2 && r.lines[0].unit === 'BOX' && r.lines[0].leftstock === 24 && r.lines[0].stockunit === 'EA' && r.lines[1].leftstock === 6);
  await refused('which unit, in MCP', tool('ship_order', { id: order.id, date: day, lines: [{ sku, qty: 1 }] }), '', 'BOX and EA');
  await good('half a box shipped', tool('ship_order', { id: order.id, date: day, lines: [{ sku, qty: 0.5, unit: 'box' }] }), (r) => r.lines.length === 1 && r.lines[0].qty === 0.5 && r.lines[0].unit === 'BOX');
  ok('units: 6 fewer', await onhand(item.id) === 54);
  const ship = await good('the rest shipped', api('POST', `/orders/${order.id}/ship`, { date: day, lines: [{ qty: 1.5 }, { qty: 6 }] }), (r) => r.lines.length === 2);
  ok('units: 24 fewer', await onhand(item.id) === 30);
  const invoice = await good('invoiced at the price of a box', api('POST', `/shipments/${ship.id}/invoice`, { date: day }), (r) => r.goods === 84 && r.lines[0].unit === 'BOX');
  await good('voided, and back in stock', api('POST', `/invoices/${invoice.id}/credit`, { kind: 'V', date: day, reason: 'API test', restock: 'Y' }), (r) => r.owed === 0);
  ok('units: 24 back', await onhand(item.id) === 54);

  // Parts of a whole add up to it, however it is rounded
  const byDozen = await good('kept by the dozen', api('POST', '/items', { sku: `DOZ-${code}`, name: 'API test', unit: 'DOZ', price: 48, type: 'M' }), (r) => r.unit === 'DOZ');
  await good('5 dozen', api('POST', `/items/${byDozen.id}/stock`, { kind: 'R', qty: 60, unit: 'EA', unitcost: 1, date: day, ref: 'API TEST' }), (r) => r.onhand === 5 && r.cost === 12);
  const few = await good('sold one by one', api('POST', '/orders', { custid: cid, date: day, ref: 'API TEST', lines: [{ sku: byDozen.sku, qty: 12, unit: 'EA', price: 4 }] }), (r) => r.total === 48);
  for (const qty of [1, 1, 5, 4, 1]) await good(`${qty} of 12`, api('POST', `/orders/${few.id}/ship`, { date: day, lines: [{ qty }] }), (r) => r.lines[0].qty === qty);
  ok('units: one dozen less', await onhand(byDozen.id) === 4, await onhand(byDozen.id));

  // Making
  await good('parts by the box', api('PUT', `/items/${byDozen.id}/parts`, { lines: [{ sku, qty: 0.5, unit: 'box' }] }), (r) => r[0].unit === 'BOX' && r[0].qty === 0.5 && r[0].stockunit === 'EA');
  await refused('parts by the foot', api('PUT', `/items/${byDozen.id}/parts`, { lines: [{ sku, qty: 1, unit: 'FT' }] }), 'line1', 'FT');
  const work = await good('work order for 24', api('POST', '/work-orders', { sku: byDozen.sku, qty: 24, unit: 'EA', date: day }), (r) => r.qty === 2 && r.unit === 'DOZ' && r.parts[0].need === 10 && r.parts[0].unit === 'EA');
  await good('issued', api('POST', `/work-orders/${work.id}/issue`, { date: day }), (r) => r.cost === 23);
  await good('finished', api('POST', `/work-orders/${work.id}/finish`, { date: day, qty: 2 }), (r) => r.status === 'D');
  ok('units: used and made', await onhand(item.id) === 44 && await onhand(byDozen.id) === 6);

  // What is used stays
  const box = (await api('GET', '/units?search=BOX')).body.find((u) => u.code === 'BOX');
  await refused('archiving BOX', api('POST', `/units/${box.id}/archive`), '', 'still items');
  await refused('another kind for BOX', api('PUT', `/units/${box.id}`, { code: 'BOX', name: box.name, kind: 'C', factor: 12, active: 'Y', changed: box.changed }), 'kind', '');
  await good('the unused one archived', api('POST', `/units/${unitId}/archive`), (r) => r.active === 'N' && r.factor === other.factor);
  await good('the log tells', api('GET', `/items/${item.id}/notes`), (r) => r.rows.some((n) => n.text === 'Conversions changed') && r.rows.some((n) => n.label === 'Sold in' && n.now === 'BOX'));

  // Put away: nothing in stock, and out of the lists
  await api('PUT', `/items/${byDozen.id}/parts`, { lines: [] });
  for (const id of [item.id, byDozen.id]) {
    await good('emptied', api('POST', `/items/${id}/stock`, { kind: 'A', qty: -(await onhand(id)), date: day, ref: 'API TEST' }), (r) => r.onhand === 0);
    await good('archived', api('POST', `/items/${id}/archive`), (r) => r.active === 'N');
  }
}

// Roles: who may do what, and see which amounts
async function access(admin, day, vendor, lamp) {
  const A = admin.auth;
  const newRole = async (rights, more = {}) => {
    const { status, body } = await call(A, 'POST', '/api/roles', { name: `test.${random().slice(0, 10)}`, about: 'API test', rights, ...more });
    ok(`role with ${rights.slice(0, 3)}`, status === 201, body);
    if (body.id) madeRoles.push(body.id);
    return body;
  };

  // Someone with no roles can do nothing, here and in RPG
  const nobody = await newUser();
  for (const route of routes.filter((x) => !['', 'nobody'].includes(x.needs))) {
    const got = await call(nobody.auth, route.method, `/api${route.path.replace(/:id/, '1')}`, route.method === 'GET' ? undefined : {});
    ok(`no roles, ${route.method} ${route.path}`, got.status === 403 && /roles don't let you/.test(got.body.message), got);
  }
  // Every field there is, as RPG reads what it knows and it can't be null
  const names = 'name contact phone email address city region postcode sku unit username ibmiuser about taxno ref carrier tracking'.split(' ');
  const full = JSON.stringify({
    ...Object.fromEntries(names.map((name) => [name, 'x'])), id: 1, party: 1, descr: 'customers', kind: 'A', type: 'A', active: 'Y', acctno: 1000, date: day,
    creditlim: 1, taxrate: 1, terms: 1, invdays: 1, price: 1, reorder: 1, qty: 1, amount: 1, unitcost: 1, freight: 1, changed: '2026-01-01-00.00.00.000000', text: 'x', lines: [], code: 'X', factor: 1, sellunit: '', buyunit: '',
  });
  for (const action of ['cust.save', 'vend.save', 'item.save', 'acct.add', 'acct.save', 'user.save', 'role.save', 'set.save', 'arch.set', 'inv.credit', 'user.code', 'token.end', 'item.stock', 'bom.save',
    'entry.post', 'entry.reverse', 'order.save', 'order.cancel', 'order.release', 'ship.post', 'inv.post', 'inv.pay', 'po.save', 'po.cancel', 'rcpt.post', 'bill.post', 'bill.pay', 'work.add', 'work.issue', 'work.finish', 'work.cancel', 'unit.save', 'itun.save', 'note.add', 'note.remove']) {
    const [got] = await db.query('CALL KLAPI(?, ?, ?)', [nobody.id, action, full]);
    ok(`no roles, RPG ${action}`, got.ok === 'N' && /roles don't let you/.test(got.message), got);
  }
  ok('no roles, no summary', JSON.stringify((await call(nobody.auth, 'GET', '/api/summary')).body) === '{}');
  ok('no roles, no rights', (await call(nobody.auth, 'GET', '/api/session')).body.rights.length === 0);

  // Everything but the amounts
  const all = (await call(A, 'GET', '/api/rights')).body;
  const sees = await newRole(all.map((x) => x.code).filter((code) => code.endsWith('.see')));
  ok('role saved as asked', sees.rights.length === 13 && sees.rights.every((code) => code.endsWith('.see')), sees);
  const looker = await newUser(sees.name);
  const L = looker.auth;
  for (const name of ['summary', 'customers', 'vendors', 'items', 'units', 'orders', 'shipments', 'invoices', 'purchase-orders', 'receipts', 'bills', 'work-orders', 'accounts', 'entries']) {
    const { status, body } = await call(L, 'GET', `/api/${name}`);
    ok(`no amounts in ${name}`, status === 200 && amountsIn(body).length === 0, amountsIn(body).slice(0, 5));
    for (const row of (Array.isArray(body) ? body.slice(0, 3) : [])) {
      const one = await call(L, 'GET', `/api/${name}/${row.id ?? row.acctno}`);
      ok(`no amounts in one of ${name}`, one.status === 200 && amountsIn(one.body).length === 0, amountsIn(one.body));
    }
  }
  ok('no amounts in movements', amountsIn((await call(L, 'GET', `/api/items/${lamp.id}/movements`)).body).length === 0);
  await lists(A, L, amountsIn);
  for (const name of ['receivables', 'payables', 'balances', 'users', 'roles', 'rights']) ok(`${name} refused`, (await call(L, 'GET', `/api/${name}`)).status === 403);

  // Purchasing: one works orders, another can also make items. Rights add up
  const buyer = await newUser('Purchasing');
  const both = await newUser('Purchasing', 'Production');
  const po = await call(buyer.auth, 'POST', '/api/purchase-orders', { vendid: vendor.id, date: day, ref: 'API TEST', lines: [{ sku: 'LAMP-DESK', qty: 1, cost: 20 }] });
  ok('buyer adds an order', po.status === 201 && po.body.total === 20, po);
  ok('buyer cancels it', (await call(buyer.auth, 'POST', `/api/purchase-orders/${po.body.id}/cancel`)).body.status === 'X');
  ok('buyer archives it', (await call(buyer.auth, 'POST', `/api/purchase-orders/${po.body.id}/archive`)).body.active === 'N');
  ok('buyer adds no item', (await call(buyer.auth, 'POST', '/api/items', { sku: 'NO', name: 'No' })).status === 403);
  ok('buyer sees no price', (await call(buyer.auth, 'GET', `/api/items/${lamp.id}`)).body.price === undefined);
  ok('buyer sees cost', (await call(buyer.auth, 'GET', `/api/items/${lamp.id}`)).body.cost > 0);
  ok('buyer sees no customers', (await call(buyer.auth, 'GET', '/api/customers')).status === 403);
  ok('buyer has no work orders', (await call(buyer.auth, 'GET', '/api/work-orders')).status === 403);
  ok('two roles add up', (await call(both.auth, 'GET', '/api/work-orders')).status === 200 && (await call(both.auth, 'GET', '/api/purchase-orders')).status === 200);

  // What someone can't see, they can't send, and it isn't lost when they save
  const clerkRole = await newRole(['customers.change', 'customers.add', 'items.change']);
  ok('needed rights added', clerkRole.rights.includes('customers.see') && clerkRole.rights.includes('items.see'), clerkRole);
  const clerk = await newUser(clerkRole.name);
  const cust = (await call(A, 'POST', '/api/customers', { name: 'Hidden limit test', creditlim: 777, taxrate: 1 })).body;
  const seen = (await call(clerk.auth, 'GET', `/api/customers/${cust.id}`)).body;
  ok('credit limit not seen', seen.creditlim === undefined && seen.taxrate === 1, seen);
  const { id: _, changedby: __, ...back } = seen;
  const kept = await call(clerk.auth, 'PUT', `/api/customers/${cust.id}`, { ...back, city: 'Fargo' });
  ok('saved without it', kept.status === 200 && kept.body.city === 'Fargo' && kept.body.creditlim === undefined, kept);
  const after = (await call(A, 'GET', `/api/customers/${cust.id}`)).body;
  ok('credit limit kept', after.creditlim === 777, after);
  const sent = await call(clerk.auth, 'PUT', `/api/customers/${cust.id}`, { ...back, changed: after.changed, creditlim: 9999 });
  ok('credit limit can\'t be sent', sent.status === 403 && sent.body.field === 'creditlim', sent);
  const price = (await call(A, 'GET', `/api/items/${lamp.id}`)).body;
  const { id: i1, changedby: i2, onhand: i3, ...item } = (await call(clerk.auth, 'GET', `/api/items/${lamp.id}`)).body;
  ok('item saved without price', (await call(clerk.auth, 'PUT', `/api/items/${lamp.id}`, item)).status === 200);
  ok('price kept', (await call(A, 'GET', `/api/items/${lamp.id}`)).body.price === price.price);
  ok('clerk may not archive', (await call(clerk.auth, 'POST', `/api/customers/${cust.id}/archive`)).status === 403);
  const sly = await call(clerk.auth, 'PUT', `/api/customers/${cust.id}`, { ...back, changed: after.changed, active: 'N' });
  ok('nor by saving', sly.status === 422 && /archive/.test(sly.body.message), sly);
  ok('customer archived', (await call(A, 'POST', `/api/customers/${cust.id}/archive`)).body.active === 'N');
  const list = async (query) => (await call(A, 'GET', `/api/customers${query}`)).body.some((x) => x.id === cust.id);
  ok('archived is out of the list', !(await list('')) && await list('?archived=Y'));
  ok('brought back', (await call(A, 'POST', `/api/customers/${cust.id}/restore`)).body.active === 'Y' && await list(''));
  await call(A, 'POST', `/api/customers/${cust.id}/archive`);

  // Changing a role works at once, and AI tools follow it
  const token = (await call(admin.auth, 'POST', '/api/roles', { name: `test.${random().slice(0, 10)}`, rights: ['tokens.make', 'items.see'] })).body;
  madeRoles.push(token.id);
  const maker = await newUser(token.name);
  const T = { Authorization: `Bearer ${(await call(maker.auth, 'POST', '/api/tokens', { name: 't' })).body.token}` };
  const toolList = async () => (await call(T, 'POST', '/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/list' })).body.result.tools;
  const before = await toolList();
  ok('tools by right', before.map((t) => t.name).join() === 'overview,find,get,notes,notes_for_me,convert' && before[1].inputSchema.properties.what.enum.join() === 'items,units', before);
  const find = await call(T, 'POST', '/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'find', arguments: { what: 'items' } } });
  ok('no amounts for AI', amountsIn(JSON.parse(find.body.result.content[0].text)).length === 0 && !find.body.result.isError, find);
  const other = await call(T, 'POST', '/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'find', arguments: { what: 'customers' } } });
  ok('AI refused the rest', other.body.result.isError && /roles don't let you/.test(other.body.result.content[0].text), other);
  const wider = await call(A, 'PUT', `/api/roles/${token.id}`, { name: token.name, about: '', active: 'Y', rights: ['items.see', 'items.change'], changed: token.changed });
  ok('role changed', wider.status === 200, wider);
  ok('AI tools follow at once', (await toolList()).some((t) => t.name === 'change_item'));
  await call(A, 'PUT', `/api/roles/${token.id}`, { name: token.name, about: '', active: 'N', rights: ['items.see'], changed: wider.body.changed });
  ok('inactive role gives nothing', (await call(T, 'GET', '/api/items')).status === 403);

  // Roles and users themselves
  const adminRole = (await call(A, 'GET', '/api/roles')).body.find((x) => x.isadmin === 'Y');
  const cut = await call(A, 'PUT', `/api/roles/${adminRole.id}`, { name: adminRole.name, about: '', active: 'Y', rights: ['items.see'], changed: adminRole.changed });
  ok('administrator role stays', cut.status === 422, cut);
  ok('no such right', (await call(A, 'POST', '/api/roles', { name: 'test.no', rights: ['items.eat'] })).body.field === 'rights');
  ok('admin can\'t be given', (await call(A, 'POST', '/api/roles', { name: 'test.no', rights: ['admin'] })).body.field === 'rights');
  ok('no such role', (await call(A, 'POST', '/api/users', { username: 'test.no', name: 'x', roles: [999999] })).body.field === 'roles');
  const { id: uid, web, changedby, rolenames, ...user } = (await call(A, 'GET', `/api/users/${clerk.id}`)).body;
  ok('user has role', user.roles.join() === String(clerkRole.id), user);
  const two = await call(A, 'PUT', `/api/users/${uid}`, { ...user, roles: [...user.roles, sees.id] });
  ok('second role given', two.status === 200 && two.body.roles.length === 2, two);
  ok('and works', (await call(clerk.auth, 'GET', '/api/orders')).status === 200);
  // As this user was changed through Keel, say again that it is a test one
  await db.change('UPDATE KLUSER SET CHANGEDBY = ? WHERE ID = ?', ['api test', uid]);
}

// Each company is on its own. Only tried when there is a second one
async function companies(admin, day) {
  if (!second) { console.log('Only one company, so nothing was tried between companies'); return; }
  const here = home.id;
  const there = second.id;
  const lib = second.library;
  const inThere = (run) => db.within(lib, run);
  const session = async (user) => (await call(user.auth, 'GET', '/api/session')).body;
  const bearer = (token) => ({ Authorization: `Bearer ${token}` });

  // There is one set of programs, which don't say where they are or whose data they use
  const strays = await db.query(`SELECT B.PROGRAM_NAME, B.BOUND_SERVICE_PROGRAM_LIBRARY FROM QSYS2.BOUND_SRVPGM_INFO B
    WHERE B.PROGRAM_LIBRARY = '${db.LIBRARY}' AND B.BOUND_SERVICE_PROGRAM LIKE 'KL%' AND B.BOUND_SERVICE_PROGRAM_LIBRARY <> '*LIBL'`);
  ok('programs are found by the library list', strays.length === 0, strays.slice(0, 3));
  const copies = await db.query(`SELECT PROGRAM_NAME FROM QSYS2.PROGRAM_INFO WHERE PROGRAM_LIBRARY = '${lib}' AND PROGRAM_NAME LIKE 'KL%'`);
  ok('no programs in the other company', lib === db.LIBRARY || copies.length === 0, copies.slice(0, 3));

  // A user here is nobody there, and nor is their session
  const outsider = await newUser('User');
  ok('only the company they are in', (await session(outsider)).companies.map((c) => c.id).join() === String(here), await session(outsider));
  ok('not a user there, no way in', (await enter(outsider, there)).status === 403);
  ok('no such company', (await enter(outsider, 999999)).status === 403);
  const forged = await call({ Cookie: outsider.auth.Cookie.replace(/=\d+\./, `=${there}.`) }, 'GET', '/api/session');
  ok('nor with a changed cookie', forged.status === 401, forged);
  const [{ n: free }] = await inThere(() => db.query('SELECT MAX(ID) + 1000 AS N FROM KLUSER'));
  const [direct] = await inThere(() => db.query('CALL KLAPI(?, ?, ?)', [Number(free), 'order.cancel', '{"id":1}']));
  ok('nor through its RPG', direct.ok === 'N', direct);

  // The same name there with another password is someone else
  await inThere(async () => {
    await db.change('INSERT INTO KLUSER (USERNAME, NAME, CHANGEDBY) VALUES (?, ?, ?)', [outsider.username, 'API test', 'api test']);
    await db.change("INSERT INTO KLWEBPW (USERID, PWHASH) SELECT ID, 'scrypt:32768:8:1:00:00000000000000000000000000000000' CONCAT '00000000000000000000000000000000' FROM KLUSER WHERE USERNAME = ?", [outsider.username]);
  });
  outsider.auth = { Cookie: (await call({}, 'POST', '/api/session', { username: outsider.username, password: outsider.password })).cookie };
  ok('the same name isn\'t enough', (await session(outsider)).companies.length === 1 && (await enter(outsider, there)).status === 403);

  // Looks here, runs the place there
  const both = await newUser('View only');
  await join(both, 'Administrator');
  ok('two companies to choose from', (await session(both)).companies.length === 2 && (await session(both)).company.id === here);
  ok('can\'t add here', (await call(both.auth, 'POST', '/api/customers', { name: 'Company test' })).status === 403);
  const hereToken = (await call(both.auth, 'POST', '/api/tokens', { name: 'here' })).body.token;
  const old = { ...both.auth };
  ok('went there', (await enter(both, there)).status === 200 && (await session(both)).company.id === there);
  ok('with their rights there', (await session(both)).roles.join() === 'Administrator' && (await session(both)).id === both.there, await session(both));
  const settings = (await call(both.auth, 'GET', '/api/settings')).body;
  ok('its own library', settings.library === lib && lib !== home.library, settings);
  const added = await call(both.auth, 'POST', '/api/customers', { name: 'Company test' });
  ok('can add there', added.status === 201, added);
  try {
    const names = async (auth) => (await call(auth, 'GET', '/api/customers?search=Company%20test')).body.length;
    ok('it is only there', (await names(both.auth)) === 1 && (await names(admin.auth)) === 0);
    const thereToken = (await call(both.auth, 'POST', '/api/tokens', { name: 'there' })).body.token;
    ok('tokens stay in their company', (await names(bearer(thereToken))) === 1 && (await names(bearer(hereToken))) === 0);
    ok('a token can\'t move', (await call(bearer(hereToken), 'PUT', '/api/session', { company: there })).status === 403);
    ok('each company lists its own', (await call(both.auth, 'GET', '/api/tokens')).body.map((t) => t.name).join() === 'there' && (await call(old, 'GET', '/api/tokens')).body.map((t) => t.name).join() === 'here');
    const overview = await call(bearer(thereToken), 'POST', '/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'overview', arguments: {} } });
    ok('AI tool is there', JSON.parse(overview.body.result.content[0].text).you.company.id === there, overview);

    // Administrators see everyone's tokens in their own company
    const all = async (auth) => (await call(auth, 'GET', '/api/tokens/all')).body;
    const mine = async (auth) => (await all(auth)).filter((t) => t.username === both.username).map((t) => t.name).sort().join();
    ok('tokens here', (await mine(admin.auth)) === 'here', await all(admin.auth));
    ok('tokens there', (await mine(both.auth)) === 'there', await all(both.auth));
    ok('no secrets in the list', (await all(admin.auth)).every((t) => Object.keys(t).sort().join() === 'created,expires,id,name,username'));
    const idOf = async (auth, name) => (await all(auth)).find((t) => t.username === both.username && t.name === name).id;
    ok('a token can\'t list them', (await call(bearer(thereToken), 'GET', '/api/tokens/all')).status === 403);
    const spare = (await call(both.auth, 'POST', '/api/tokens', { name: 'spare' })).body.token;
    ok('taken back there', (await call(both.auth, 'POST', `/api/tokens/${await idOf(both.auth, 'spare')}/end`)).status === 200 && (await call(bearer(spare), 'GET', '/api/session')).status === 401);
    const theirs = await idOf(admin.auth, 'here');
    ok('taken back here', (await call(admin.auth, 'POST', `/api/tokens/${theirs}/end`)).status === 200 && (await call(bearer(hereToken), 'GET', '/api/session')).status === 401);
    ok('not twice', (await call(admin.auth, 'POST', `/api/tokens/${theirs}/end`)).status === 422);
    const [{ id: signedIn }] = await db.query("SELECT ID FROM KLSESS WHERE USERID = ? AND KIND = 'S' ORDER BY ID DESC", [both.id]);
    ok('a sign-in isn\'t a token', (await call(admin.auth, 'POST', `/api/tokens/${Number(signedIn)}/end`)).status === 422);

    // Made for another company than the one they are in
    ok('no token for a company they aren\'t in', (await call(outsider.auth, 'POST', '/api/tokens', { name: 'no', company: there })).status === 403);
    const maker = await newUser('User');
    await join(maker, 'Warehouse');
    ok('nor without the right there', (await call(maker.auth, 'POST', '/api/tokens', { name: 'no', company: there })).status === 403);
    const far = await call(old, 'POST', '/api/tokens', { name: 'far', company: there });
    ok('token for another company', far.status === 201 && (await names(bearer(far.body.token))) === 1, far.status);

    // Saved searches are for one person, in one company
    if (!admin.there) await join(admin, 'Administrator');
    const keepIt = (who, body) => call(who, 'POST', '/api/searches', { list: 'orders', name: 'Mine', query: 'f=open', ...body });
    const saved = async (who) => (await call(who, 'GET', '/api/session')).body.searches.map((x) => `${x.list} ${x.name} ${x.query} ${x.main}`).join('; ');
    ok('none saved yet', (await saved(admin.auth)) === '');
    ok('search saved', (await keepIt(admin.auth, { main: 'Y' })).status === 201 && (await saved(admin.auth)) === 'orders Mine f=open true', await saved(admin.auth));
    await keepIt(admin.auth, { query: "custname=Zo\u00eb's&g=date:month" });
    ok('saved again under its name', (await saved(admin.auth)) === "orders Mine custname=Zo\u00eb's&g=date:month false", await saved(admin.auth));
    await keepIt(admin.auth, { main: 'Y' });
    const two = await keepIt(admin.auth, { name: 'Other', main: 'Y' });
    ok('one opens by itself', two.body.filter((x) => x.main).map((x) => x.name).join() === 'Other', two.body);
    ok('others don\'t see them', (await saved(outsider.auth)) === '');
    await call(outsider.auth, 'DELETE', `/api/searches/${two.body[0].id}`);
    ok('nor remove them', (await call(admin.auth, 'GET', '/api/session')).body.searches.length === 2);
    await enter(admin, there);
    ok('none in the other company', (await saved(admin.auth)) === '');
    ok('saved there', (await keepIt(admin.auth, { name: 'There' })).body.length === 1);
    await enter(admin, here);
    ok('removed', (await call(admin.auth, 'DELETE', `/api/searches/${two.body[0].id}`)).body.length === 1);
    ok('no such list', (await keepIt(admin.auth, { list: 'nope' })).status === 422 && (await keepIt(admin.auth, { name: '' })).status === 422);
    ok('not with a token', (await keepIt(bearer(thereToken))).status === 403);

    // Many at once, in both
    const mixed = await Promise.all(Array.from({ length: 24 }, (_, i) => call(i % 2 ? both.auth : admin.auth, 'GET', '/api/settings').then((x) => x.body.library === (i % 2 ? lib : home.library))));
    ok('at the same time', mixed.every(Boolean), mixed);

    // A page still showing the other company does nothing
    const stale = await call(both.auth, 'POST', '/api/customers', { name: 'Company test 2' }, { 'X-Keel-Company': String(here) });
    ok('old page refused', stale.status === 409, stale);
    ok('right page works', (await call(both.auth, 'GET', '/api/customers', undefined, { 'X-Keel-Company': String(there) })).status === 200);

    // Users are each company's own
    const warehouse = (await call(both.auth, 'GET', '/api/roles')).body.find((x) => x.name === 'Warehouse');
    const clerk = { username: `test.${random().slice(0, 10)}`, password: random() };
    made.push(clerk);
    const person = await call(both.auth, 'POST', '/api/users', { username: clerk.username, name: 'API test', roles: [warehouse.id] });
    ok('new user there', person.status === 201, person);
    await inThere(() => db.change("UPDATE KLUSER SET CHANGEDBY = 'api test' WHERE USERNAME = ?", [clerk.username]));
    ok('not here', !(await call(admin.auth, 'GET', '/api/users')).body.some((u) => u.username === clerk.username));
    const { code } = (await call(both.auth, 'POST', `/api/users/${person.body.id}/code`)).body;
    const set = await call({}, 'POST', '/api/password', { username: clerk.username, code, password: clerk.password });
    clerk.auth = { Cookie: set.cookie };
    ok('a code works there', set.status === 200 && (await session(clerk)).company.id === there && (await session(clerk)).roles.join() === 'Warehouse', set);
    ok('their only company', (await session(clerk)).companies.length === 1 && (await enter(clerk, here)).status === 403);

    // Too many tries there doesn't lock them out here
    await inThere(() => db.change('UPDATE KLWEBPW SET FAILS = 5, LOCKUNTIL = CURRENT TIMESTAMP + 15 MINUTES WHERE USERID = ?', [maker.there]));
    maker.auth = { Cookie: (await call({}, 'POST', '/api/session', { username: maker.username, password: maker.password })).cookie };
    ok('locked there, not here', (await session(maker)).companies?.map((c) => c.id).join() === String(here), await session(maker));

    // Its books are its own
    const entry = await call(both.auth, 'POST', '/api/entries', { date: day, descr: 'API test', lines: [{ acctno: 6300, debit: 1 }, { acctno: 1000, credit: 1 }] });
    ok('entry there', entry.status === 201, entry);
    ok('reversed there', (await call(both.auth, 'POST', `/api/entries/${entry.body.id}/reverse`, { date: day })).status === 201);
    const [sum] = await inThere(() => db.query('SELECT COALESCE(SUM(AMOUNT), 0) AS N FROM KLLINE'));
    ok('its books balance', Number(sum.n) === 0, sum);
  } finally {
    await inThere(() => db.change("DELETE FROM KLCUST WHERE NAME LIKE 'Company test%'"));
  }
  ok('back here', (await enter(both, here)).status === 200 && (await session(both)).company.id === here);
  ok('signed out of both', (await call(both.auth, 'DELETE', '/api/session')).status === 200 && (await call(both.auth, 'GET', '/api/session')).status === 401
    && (await inThere(() => db.query("SELECT ID FROM KLSESS WHERE USERID = ? AND KIND = 'S'", [both.there]))).length === 0);
}

// Notes on records, who is told, and the log of what was changed
async function notes(admin, day, vendor, lamp) {
  const A = admin.auth;
  const add = (who, where, body) => call(who.auth, 'POST', `/api${where}/notes`, body);
  const read = async (who, where, query = '') => (await call(who.auth, 'GET', `/api${where}/notes${query}`)).body.rows;
  const says = (rows) => rows.filter((x) => x.type === 'change').map((x) => x.text);
  const inbox = async (who, query = '') => (await call(who.auth, 'GET', `/api/inbox${query}`)).body;
  const role = async (...rights) => { const { body } = await call(A, 'POST', '/api/roles', { name: `test.${random().slice(0, 10)}`, rights }); madeRoles.push(body.id); return body.name; };
  const writer = await newUser(await role('notes.write', 'orders.see', 'customers.see'));
  const looker = await newUser(await role('orders.see', 'customers.see', 'items.see', 'invoices.see', 'pos.see'));
  const packer = await newUser(await role('items.see', 'notes.write'));

  // Each change is logged, with amounts only for those who may see them
  const cust = (await call(A, 'POST', '/api/customers', { name: 'Notes test', creditlim: 500, taxrate: 5 })).body;
  const c = `/customers/${cust.id}`;
  ok('adding is logged', says(await read(admin, c)).join() === 'Added', await read(admin, c));
  const { id, changedby, ...fields } = cust;
  const moved = (await call(A, 'PUT', `/api${c}`, { ...fields, city: 'Fargo', taxrate: 6.5, creditlim: 900 })).body;
  const log = says(await read(admin, c));
  ok('changes are logged', log.length === 4 && ['City: blank -> Fargo', 'Tax rate: 5 -> 6.5', 'Credit limit: 500.00 -> 900.00'].every((x) => log.includes(x)), log);
  ok('no hidden amount in the log', !JSON.stringify(await read(looker, c)).match(/Credit limit|900/) && says(await read(looker, c)).length === 3, await read(looker, c));
  await call(A, 'PUT', `/api${c}`, { ...fields, changed: moved.changed, city: 'Fargo', taxrate: 6.5, creditlim: 900 });
  await call(A, 'PUT', `/api${c}`, { ...fields, city: 'Old copy' });
  ok('nothing changed, nothing logged', says(await read(admin, c)).length === 4, says(await read(admin, c)));

  const line = (sku, qty, price) => ({ sku, qty, price });
  const order = (await call(A, 'POST', '/api/orders', { custid: id, date: day, ref: 'API TEST', lines: [line('LAMP-DESK', 3, 45)] })).body;
  const o = `/orders/${order.id}`;
  const again = await call(A, 'PUT', `/api${o}`, { custid: id, date: day, ref: 'API TEST', changed: order.changed, lines: [line('LAMP-DESK', 2, 40), line('SCREW-BOX', 1, 9)] });
  ok('order changed for the log', again.status === 200, again);
  const olog = says(await read(admin, o));
  ok('lines are logged', olog.length === 4 && ['LAMP-DESK quantity: 3 -> 2', 'LAMP-DESK price: 45.00 -> 40.00', 'SCREW-BOX quantity: 0 -> 1'].every((x) => olog.includes(x)), olog);
  ok('no hidden price in the log', says(await read(looker, o)).length === 3 && !/price/i.test(says(await read(looker, o)).join()), await read(looker, o));
  const short = await call(A, 'POST', `/api${o}/ship`, { date: day, lines: [{ qty: 99 }, { qty: 0 }] });
  ok('a refused shipment isn\'t logged', short.status === 422 && says(await read(admin, o)).length === 4);
  const ship = (await call(A, 'POST', `/api${o}/ship`, { date: day, lines: [{ qty: 1 }, { qty: 0 }] })).body;
  const invoice = (await call(A, 'POST', `/api/shipments/${ship.id}/invoice`, { date: day })).body;
  const events = says(await read(admin, o));
  ok('shipment and invoice are logged', events.includes(`Shipment: ${ship.id}`) && events.includes(`Invoice: ${invoice.id}`), events);
  ok('but not to those who may not see shipments', !says(await read(looker, o)).some((x) => x.startsWith('Shipment')) && says(await read(looker, o)).some((x) => x.startsWith('Invoice')));
  await call(A, 'POST', `/api/invoices/${invoice.id}/payments`, { date: day, amount: 7, ref: 'API TEST' });
  ok('payment is logged', says(await read(admin, `/invoices/${invoice.id}`)).join('; ').includes('Amount paid: 7.00'), await read(admin, `/invoices/${invoice.id}`));
  ok('its amount is hidden', says(await read(looker, `/invoices/${invoice.id}`)).join('; ') === 'Payment: API TEST; Added', await read(looker, `/invoices/${invoice.id}`));
  await call(A, 'POST', `/api${o}/cancel`);
  ok('status is logged', says(await read(admin, o)).some((x) => /^Status: Open -> /.test(x)), says(await read(admin, o)));
  await call(A, 'POST', `/api/invoices/${invoice.id}/payments`, { date: day, amount: Number((invoice.total - 7).toFixed(2)), ref: 'API TEST' });
  ok('archived', (await call(A, 'POST', `/api${c}/archive`)).status === 200 && (await call(A, 'POST', `/api${c}/restore`)).status === 200);
  ok('archiving is logged once', says(await read(admin, c)).slice(0, 2).join() === 'Brought back,Archived' && says(await read(admin, c)).length === 6, says(await read(admin, c)));

  // Writing one
  const words = 'First line\n  "second" \\ line\n\nZo\u00eb \u20ac5 \ud83d\ude80 <b>no</b>';
  const wrote = await add(writer, o, { text: `  ${words.replace('\n', '\r\n')}  `, tell: [admin.username.toUpperCase(), admin.username] });
  ok('note written', wrote.status === 201 && wrote.body.rows[0].text === words && wrote.body.rows[0].mine && wrote.body.rows[0].told === 'API test', wrote);
  const note = wrote.body.rows[0];
  ok('time is now', Math.abs(new Date(note.at) - Date.now()) < 300_000, note.at);
  ok('others read it', (await read(looker, o, '?changes=N')).map((x) => [x.text, x.mine]).join() === [words, false].join());
  ok('longest note', (await add(writer, o, { text: '\u20ac'.repeat(2000) })).body.rows?.[0].text.length === 2000);
  ok('too long', (await add(writer, o, { text: 'x'.repeat(2001) })).body.field === 'text');
  ok('blank note', (await add(writer, o, { text: ' \n ' })).body.field === 'text');
  ok('no control characters', (await add(writer, o, { text: 'a\u0007b' })).status === 422);
  ok('no such user', (await add(writer, o, { text: 'x', tell: ['nobody.here'] })).body.field === 'tell');
  ok('can\'t tell who may not see it', /may not see/.test((await add(writer, o, { text: 'x', tell: [packer.username] })).body.message));
  ok('only lookers can\'t write', (await add(looker, o, { text: 'x' })).status === 403);
  ok('nor on what they can\'t see', (await add(packer, o, { text: 'x' })).status === 403 && (await call(packer.auth, 'GET', `/api${o}/notes`)).status === 403);
  ok('no such record', (await add(admin, '/orders/99999999', { text: 'x' })).status >= 400 && (await call(A, 'GET', '/api/orders/99999999/notes')).status === 404);
  ok('refused ones aren\'t there', (await read(admin, o, '?changes=N')).length === 2);
  for (const [path, one] of [['vendors', vendor.id], ['items', lamp.id], ['accounts', 1000], ['shipments', ship.id], ['invoices', invoice.id]]) {
    const got = await add(admin, `/${path}/${one}`, { text: 'API test note' });
    ok(`note on ${path}`, got.status === 201 && got.body.rows[0].text === 'API test note', got);
  }
  for (const path of ['purchase-orders', 'receipts', 'bills', 'work-orders', 'entries']) {
    const [one] = (await call(A, 'GET', `/api/${path}`)).body;
    ok(`note on ${path}`, (await add(admin, `/${path}/${one.id}`, { text: 'API test note' })).status === 201);
  }
  const people = await call(writer.auth, 'GET', '/api/people?about=orders');
  ok('who can be told', people.body.some((p) => p.username === looker.username) && !people.body.some((p) => p.username === packer.username), people);
  ok('not about what they can\'t see', (await call(writer.auth, 'GET', '/api/people?about=items')).status === 403 && (await call(writer.auth, 'GET', '/api/people?about=x')).status === 422);

  // Being told
  const mine = await inbox(admin);
  ok('told', mine.count === 1 && mine.rows[0].id === note.id && mine.rows[0].path === '/orders' && mine.rows[0].recid === order.id && mine.rows[0].title.includes('Notes test'), mine);
  ok('others aren\'t', (await inbox(looker)).count === 0 && (await call(looker.auth, 'POST', '/api/inbox/seen', { id: note.id })).status === 200 && (await inbox(admin)).count === 1);
  ok('seen', (await call(A, 'POST', '/api/inbox/seen', { id: note.id })).body.count === 0 && (await inbox(admin)).rows.length === 0 && (await inbox(admin, '?all=Y')).rows[0].seen === 'Y');
  await add(admin, o, { text: 'one', tell: [writer.username] });
  await add(admin, o, { text: 'two', tell: [writer.username, looker.username] });
  ok('count for the bell', (await call(writer.auth, 'GET', '/api/inbox/count')).body.count === 2);
  ok('all seen', (await call(writer.auth, 'POST', '/api/inbox/seen', {})).body.count === 0 && (await inbox(looker)).count === 1);

  // Taking one back
  const two = (await read(admin, o)).find((x) => x.text === 'two');
  ok('not someone else\'s', (await call(writer.auth, 'DELETE', `/api/notes/${two.id}`)).status === 422);
  ok('removed', (await call(A, 'DELETE', `/api/notes/${two.id}`)).status === 200 && !(await read(admin, o)).some((x) => x.text === 'two') && (await inbox(looker)).count === 0);
  ok('an administrator can', (await call(A, 'DELETE', `/api/notes/${note.id}`)).status === 200);

  // AI tools
  const { token } = (await call(A, 'POST', '/api/tokens', { name: 'notes' })).body;
  const tool = async (name, args) => { const { result } = (await call({ Authorization: `Bearer ${token}` }, 'POST', '/mcp', { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } })).body; const { text } = result.content[0]; return result.isError ? { error: text } : JSON.parse(text); };
  const byTool = await tool('add_note', { what: 'order', id: order.id, text: 'From a tool', tell: [writer.username] });
  ok('add_note', byTool.text === 'From a tool' && (await inbox(writer)).count === 1, byTool);
  const read2 = await tool('notes', { what: 'order', id: order.id, only_notes: true });
  ok('notes', read2.rows?.[0].text === 'From a tool' && read2.rows.every((x) => x.type === 'note'), read2);
  ok('notes with changes', (await tool('notes', { what: 'order', id: order.id })).rows.some((x) => x.type === 'change'));
  ok('people', (await tool('people', { about: 'purchase_order' })).rows?.some((p) => p.username === looker.username), await tool('people', { about: 'purchase_order' }));
  ok('notes_for_me', (await tool('notes_for_me', { all: true })).count === 0);
  ok('add_note refused', /nobody.here/.test((await tool('add_note', { what: 'order', id: order.id, text: 'x', tell: ['nobody.here'] })).error) && /what must be/.test((await tool('notes', { what: 'user', id: 1 })).error));
  await call(A, 'POST', `/api${c}/archive`);

  // The other company has its own
  if (second) {
    if (!admin.there) await join(admin, 'Administrator');
    await enter(admin, second.id);
    ok('note there', (await add(admin, '/accounts/1000', { text: 'There', tell: [admin.username] })).status === 201);
    await enter(admin, home.id);
    const bell = (await call(admin.auth, 'GET', '/api/inbox/count')).body;
    ok('told of it from here', bell.count === 0 && bell.others.length === 1 && bell.others[0].id === second.id && bell.others[0].count === 1, bell);
    ok('it stays there', !(await read(admin, '/accounts/1000')).some((x) => x.text === 'There'));
  }
}

// Settings are changed and then put back
async function settings(admin) {
  const A = admin.auth;
  const { library, changedby, ...was } = (await call(A, 'GET', '/api/settings')).body;
  const bare = (s) => ({ ...s, accounts: s.accounts.map(({ code, acctno }) => ({ code, acctno })) });
  const now = await call(A, 'PUT', '/api/settings', { ...bare(was), name: 'API test', invdays: 14 });
  try {
    ok('settings saved', now.status === 200 && now.body.name === 'API test' && now.body.invdays === 14, now);
    ok('page is told', (await call(A, 'GET', '/api/session')).body.company.name === 'API test');
    ok('old copy of settings refused', (await call(A, 'PUT', '/api/settings', { ...bare(was), name: 'x' })).status === 422);
    ok('bad days refused', (await call(A, 'PUT', '/api/settings', { ...bare(was), changed: now.body.changed, invdays: 999 })).body.field === 'invdays');
    const wrong = bare({ ...was, changed: now.body.changed });
    wrong.accounts[0].acctno = 4000;
    const account = await call(A, 'PUT', '/api/settings', wrong);
    ok('wrong account refused', account.status === 422 && account.body.field === 'line1', account);
  } finally {
    const { changed } = (await call(A, 'GET', '/api/settings')).body;
    const back = await call(A, 'PUT', '/api/settings', { ...bare(was), changed });
    ok('settings put back', back.status === 200 && back.body.name === was.name && back.body.invdays === was.invdays, back);
    await db.change('UPDATE KLSET SET CHANGEDBY = ?', [changedby]);
  }
}

async function tests() {
  // Without signing in
  for (const where of ['/', '/app.js', '/ui.js', '/shell.js', '/list.js', '/views.js', '/style.css', '/themes.css', '/theme.js', '/keel.svg']) ok(`file ${where}`, (await fetch(base + where)).status === 200);
  ok('no other files', (await fetch(`${base}/../server.js`)).status === 404 && (await fetch(`${base}/%2e%2e/auth.js`)).status === 404);
  ok('needs signing in', (await call({}, 'GET', '/api/customers')).status === 401);
  ok('made-up token refused', (await call({ Authorization: `Bearer keel_${'0'.repeat(64)}` }, 'GET', '/api/customers')).status === 401);
  ok('openapi', (await call({}, 'GET', '/api/openapi.json')).body.openapi === '3.1.0');

  const admin = await newUser('Administrator');
  const viewer = await newUser('View only');
  const A = admin.auth;

  // Who may do what
  ok('viewer looks', (await call(viewer.auth, 'GET', '/api/customers')).status === 200);
  ok('viewer may not change', (await call(viewer.auth, 'POST', '/api/customers', { name: 'No' })).status === 403);
  ok('viewer may not see users', (await call(viewer.auth, 'GET', '/api/users')).status === 403);
  ok('other sites refused', (await call(A, 'POST', '/api/customers', { name: 'No' }, { 'Sec-Fetch-Site': 'cross-site' })).status === 403);
  const form = await fetch(`${base}/api/customers`, { method: 'POST', headers: { ...A, 'Content-Type': 'text/plain' }, body: '{"name":"No"}' });
  ok('only JSON taken', form.status === 415);
  let token2;
  const token = await call(A, 'POST', '/api/tokens', { name: 'test' });
  const T = { Authorization: `Bearer ${token.body.token}` };
  ok('token works', (await call(T, 'GET', '/api/session')).body.username === admin.username, token);
  token2 = { admin: (await call(A, 'POST', '/api/tokens', { name: 'mcp' })).body.token };
  ok('token can\'t make tokens', (await call(T, 'POST', '/api/tokens', { name: 'x' })).status === 403);
  const { id: tokenId } = (await call(A, 'GET', '/api/tokens')).body.find((t) => t.name === 'test');
  await call(A, 'DELETE', `/api/tokens/${tokenId}`);
  ok('token taken back', (await call(T, 'GET', '/api/session')).status === 401);

  // Every list and the first of each
  const samples = {};
  const keep = async (where) => {
    const r = await call(A, 'GET', `/api${where}`);
    ok(`GET ${where}`, r.status === 200, r);
    samples[where] = r.body;
    return r.body;
  };
  const day = (await keep('/session')).today;
  await keep('/summary');
  const looks = async () => {
    for (const name of ['customers', 'vendors', 'items', 'units', 'orders', 'shipments', 'invoices', 'purchase-orders', 'receipts', 'bills', 'work-orders', 'accounts', 'entries', 'users', 'roles']) {
      const list = await keep(`/${name}`);
      ok(`${name} listed`, list.length > 0, list);
      for (const row of list.slice(0, 6)) {
        const one = await keep(`/${name}/${row.id ?? row.acctno}`);
        for (const [key, value] of Object.entries(row)) ok(`${name} ${key} the same`, JSON.stringify(one[key]) === JSON.stringify(value), [one[key], value]);
      }
    }
    for (const item of samples['/items']) { await keep(`/items/${item.id}/movements`); await keep(`/items/${item.id}/parts`); }
    for (const item of samples['/items'].slice(0, 6)) ok('its own unit first', (await keep(`/items/${item.id}/units`)).usable[0].unit === item.unit);
    for (const name of ['receivables', 'payables', 'balances']) await keep(`/${name}`);
  };

  // A customer: add, change, change from an old copy
  const customer = { name: 'Zoë\'s "Größe" & Co', creditlim: '5000.00', taxrate: 5.5, city: 'Fargo' };
  const added = await call(A, 'POST', '/api/customers', customer);
  ok('customer added', added.status === 201 && added.body.name === customer.name && added.body.creditlim === 5000 && added.body.changedby === admin.username, added);
  const c = added.body;
  const { id: cid, changedby, ...fields } = c;
  const changed = await call(A, 'PUT', `/api/customers/${cid}`, { ...fields, city: 'Bismarck' });
  ok('customer changed', changed.status === 200 && changed.body.city === 'Bismarck' && changed.body.changed !== c.changed, changed);
  const stale = await call(A, 'PUT', `/api/customers/${cid}`, { ...fields, city: 'Minot' });
  ok('old copy refused', stale.status === 422 && /Someone else/.test(stale.body.message), stale);
  ok('no name refused', (await call(A, 'POST', '/api/customers', { name: ' ' })).body.field === 'name');
  ok('too long refused', (await call(A, 'POST', '/api/customers', { name: 'x'.repeat(41) })).status === 422);
  ok('unknown field refused', (await call(A, 'POST', '/api/customers', { nmae: 'x' })).status === 422);
  ok('too many decimals refused', (await call(A, 'POST', '/api/customers', { name: 'x', creditlim: '1.234' })).body.field === 'creditlim');
  ok('search', (await call(A, 'GET', `/api/customers?search=${encodeURIComponent('größe')}`)).body.some((x) => x.id === cid));
  ok('search takes % as it is', (await call(A, 'GET', '/api/customers?search=%25')).body.length === 0);

  // Buy, bill and pay
  const first = (list) => list.find((x) => x.active === 'Y');
  const vendor = first((await call(A, 'GET', '/api/vendors')).body);
  const po = await call(A, 'POST', '/api/purchase-orders', { vendid: vendor.id, date: day, ref: 'API TEST', lines: [{ sku: 'lamp-desk', qty: 4, cost: 21.5 }, { sku: 'SCREW-BOX', qty: 10, cost: '4.9' }] });
  ok('purchase order', po.status === 201 && po.body.total === 135 && po.body.lines[1].cost === 4.9, po);
  const noItem = await call(A, 'POST', '/api/purchase-orders', { vendid: vendor.id, date: day, lines: [{ sku: 'LAMP-DESK', qty: 1, cost: 1 }, { sku: 'NOPE', qty: 1, cost: 1 }] });
  ok('unknown item on line 2', noItem.status === 422 && noItem.body.field === 'line2', noItem);
  const receipt = await call(A, 'POST', `/api/purchase-orders/${po.body.id}/receive`, { date: day, ref: 'API TEST', lines: [{ qty: 4 }, { qty: 6 }] });
  ok('received', receipt.status === 201 && receipt.body.goods === 115.4, receipt);
  const late = await call(A, 'PUT', `/api/purchase-orders/${po.body.id}`, { vendid: vendor.id, date: day, ref: '', changed: po.body.changed, lines: [{ sku: 'LAMP-DESK', qty: 1, cost: 1 }] });
  ok('received order not changed', late.status === 422, late);
  const cut = await call(A, 'POST', `/api/purchase-orders/${po.body.id}/cancel`);
  ok('rest cancelled', cut.body.status === 'R' && cut.body.lines[1].received === 6, cut);
  const bill = await call(A, 'POST', `/api/receipts/${receipt.body.id}/bill`, { ref: `API ${random().slice(0, 8)}`, date: day, goods: 115.4, freight: 9 });
  ok('bill', bill.status === 201 && bill.body.total === 124.4 && bill.body.lines.length === 2, bill);
  const over = await call(A, 'POST', `/api/bills/${bill.body.id}/payments`, { date: day, amount: 500 });
  ok('overpaying refused', over.status === 422 && over.body.field === 'amount', over);
  const paid = await call(A, 'POST', `/api/bills/${bill.body.id}/payments`, { date: day, amount: '124.40', ref: 'API TEST' });
  ok('bill paid', paid.body.paid === 124.4 && paid.body.payments.length === 1, paid);

  // Bring in what this test sells and uses, so it can run any number of times
  for (const [sku, qty, unitcost] of [['VARNISH', 1.7, 12], ['BOARD-OAK', 2, 10], ['LEG-OAK', 4, 4]]) {
    const [item] = (await call(A, 'GET', `/api/items?search=${sku}`)).body;
    const more = await call(A, 'POST', `/api/items/${item.id}/stock`, { kind: 'R', qty, unitcost, date: day, ref: 'API TEST' });
    ok(`${sku} brought in`, Math.abs(more.body.onhand - item.onhand - qty) < 0.0005, more);
  }

  // Sell, ship, invoice and part pay
  const order = await call(A, 'POST', '/api/orders', { custid: cid, date: day, ref: 'API TEST', lines: [{ sku: 'LAMP-DESK', qty: 3, price: 45 }] });
  ok('order', order.status === 201 && order.body.status === 'O' && order.body.total === 135, order);
  const { lines: _, ...head } = order.body;
  const more = await call(A, 'PUT', `/api/orders/${order.body.id}`, { custid: cid, date: day, ref: 'API TEST', changed: head.changed, lines: [{ sku: 'LAMP-DESK', qty: 2, price: 45 }, { sku: 'VARNISH', qty: 1.5, price: 19 }] });
  ok('order changed', more.body.total === 118.5 && more.body.lines.length === 2, more);
  const tooMany = await call(A, 'POST', `/api/orders/${order.body.id}/ship`, { date: day, lines: [{ qty: 9 }, { qty: 0 }] });
  ok('shipping too many refused', tooMany.body.field === 'line1', tooMany);
  const badDay = await call(A, 'POST', `/api/orders/${order.body.id}/ship`, { date: '2026-02-30', lines: [{ qty: 1 }] });
  ok('no such day', badDay.status === 422 && badDay.body.field === 'date', badDay);
  const ship = await call(A, 'POST', `/api/orders/${order.body.id}/ship`, { date: day, carrier: 'UPS', tracking: '1Z', freight: 8, lines: [{ qty: 2 }, { qty: 1.5 }] });
  ok('shipped', ship.status === 201 && ship.body.lines.length === 2 && ship.body.freight === 8, ship);
  const early = await call(A, 'POST', `/api/shipments/${ship.body.id}/invoice`, { date: '2020-01-01' });
  ok('early invoice refused', early.status === 422 && early.body.field === 'date', early);
  const invoice = await call(A, 'POST', `/api/shipments/${ship.body.id}/invoice`, { date: day });
  ok('invoice', invoice.status === 201 && invoice.body.goods === 118.5 && invoice.body.tax === 6.52 && invoice.body.total === 133.02, invoice);
  const part = await call(A, 'POST', `/api/invoices/${invoice.body.id}/payments`, { date: day, amount: 100, ref: 'API TEST' });
  ok('part paid', part.body.paid === 100, part);
  const held = await call(A, 'POST', '/api/orders', { custid: cid, date: day, ref: 'API TEST', lines: [{ sku: 'TABLE-OAK', qty: 20, price: 480 }] });
  ok('over credit is held', held.body.status === 'H', held);
  ok('released', (await call(A, 'POST', `/api/orders/${held.body.id}/release`)).body.status === 'O');
  ok('cancelled', (await call(A, 'POST', `/api/orders/${held.body.id}/cancel`)).body.status === 'X');

  // Make one bench
  const work = await call(A, 'POST', '/api/work-orders', { sku: 'BENCH-OAK', qty: 1, date: day });
  ok('work order', work.status === 201 && work.body.parts.length === 4, work);
  ok('issued', (await call(A, 'POST', `/api/work-orders/${work.body.id}/issue`, { date: day })).body.status === 'I');
  const done = await call(A, 'POST', `/api/work-orders/${work.body.id}/finish`, { date: day, qty: 1 });
  ok('finished', done.body.status === 'D' && done.body.cost > 0, done);

  // Stock, parts, accounts, entries
  const items = (await call(A, 'GET', '/api/items')).body;
  const bench = items.find((i) => i.sku === 'BENCH-OAK');
  const parts = (await call(A, 'GET', `/api/items/${bench.id}/parts`)).body;
  const saved = await call(A, 'PUT', `/api/items/${bench.id}/parts`, { lines: parts.map(({ sku, qty }) => ({ sku, qty })) });
  ok('parts list saved as it was', JSON.stringify(saved.body.map((p) => [p.sku, p.qty])) === JSON.stringify(parts.map((p) => [p.sku, p.qty])), saved);
  const lamp = items.find((i) => i.sku === 'LAMP-DESK');
  const up = await call(A, 'POST', `/api/items/${lamp.id}/stock`, { kind: 'A', qty: 1, date: day, ref: 'API TEST' });
  const down = await call(A, 'POST', `/api/items/${lamp.id}/stock`, { kind: 'A', qty: -1, date: day, ref: 'API TEST' });
  ok('stock up and down', up.body.onhand === lamp.onhand + 1 && down.body.onhand === lamp.onhand, [up, down]);
  const { id: iid, onhand, value, cost, changedby: by, ...itemFields } = lamp;
  ok('item saved', (await call(A, 'PUT', `/api/items/${iid}`, itemFields)).status === 200);
  const uneven = await call(A, 'POST', '/api/entries', { date: day, descr: 'API test', lines: [{ acctno: 6300, debit: 5 }, { acctno: 1000, credit: 4 }] });
  ok('uneven entry refused', uneven.status === 422, uneven);
  const entry = await call(A, 'POST', '/api/entries', { date: day, descr: 'API test', lines: [{ acctno: 6300, debit: '5.25' }, { acctno: 1000, credit: 5.25 }] });
  ok('entry', entry.status === 201 && entry.body.lines[1].amount === -5.25, entry);
  const back = await call(A, 'POST', `/api/entries/${entry.body.id}/reverse`, { date: day });
  ok('entry reversed', back.status === 201 && back.body.reverses === entry.body.id, back);
  const auto = await call(A, 'POST', `/api/entries/${bill.body.entryid}/reverse`, { date: day });
  ok('automatic entry not reversed', auto.status === 422, auto);
  const account = (await call(A, 'GET', '/api/accounts/6300')).body;
  ok('account saved', (await call(A, 'PUT', '/api/accounts/6300', { name: account.name, type: account.type, active: account.active, changed: account.changed })).status === 200);
  ok('account twice refused', (await call(A, 'POST', '/api/accounts', { acctno: 6300, name: 'x', type: 'X' })).status === 422);

  // Users and codes
  const code = await call(A, 'POST', `/api/users/${viewer.id}/code`);
  ok('code made', /^[2-9A-Z]{4}-[2-9A-Z]{4}-[2-9A-Z]{4}$/.test(code.body.code), code);
  const fresh = await call({}, 'POST', '/api/password', { username: viewer.username, code: code.body.code, password: random() });
  ok('RPG\'s code works here', fresh.status === 200, fresh);
  ok('new password signs out elsewhere', (await call(viewer.auth, 'GET', '/api/session')).status === 401);
  token2.viewer = (await call({ Cookie: fresh.cookie }, 'POST', '/api/tokens', { name: 'mcp' })).body.token;
  for (let i = 0; i < 5; i += 1) await call({}, 'POST', '/api/session', { username: viewer.username, password: 'wrong' });
  const locked = await call({}, 'POST', '/api/session', { username: viewer.username, password: 'wrong' });
  ok('locked after five tries', locked.status === 429, locked);

  // Archiving waits for unfinished business
  const unpaid = await call(A, 'POST', `/api/customers/${cid}/archive`);
  ok('customer who owes isn\'t archived', unpaid.status === 422 && /unpaid/.test(unpaid.body.message), unpaid);
  ok('unpaid invoice isn\'t archived', (await call(A, 'POST', `/api/invoices/${invoice.body.id}/archive`)).status === 422);

  // Credit part, with its tax: 33.02 is owed
  const credit = await call(A, 'POST', `/api/invoices/${invoice.body.id}/credit`, { kind: 'C', date: day, reason: 'API test', goods: 20, freight: 8 });
  ok('credited', credit.status === 201 && credit.body.credited === 29.1 && credit.body.owed === 3.92 && credit.body.credits[0].tax === 1.1 && credit.body.credits[0].refund === 0, credit);
  ok('no reason refused', (await call(A, 'POST', `/api/invoices/${invoice.body.id}/credit`, { kind: 'C', date: day, goods: 1 })).body.field === 'reason');
  ok('void after credit refused', (await call(A, 'POST', `/api/invoices/${invoice.body.id}/credit`, { kind: 'V', date: day, reason: 'x' })).status === 422);
  ok('more than is left refused', (await call(A, 'POST', `/api/invoices/${invoice.body.id}/credit`, { kind: 'C', date: day, reason: 'x', goods: 99 })).body.field === 'goods');
  await call(A, 'POST', `/api/invoices/${invoice.body.id}/payments`, { date: day, amount: 3.92, ref: 'API TEST' });

  // Void one whole, with the goods back in stock
  const stockOf = async () => (await call(A, 'GET', `/api/items/${lamp.id}`)).body;
  const o2 = (await call(A, 'POST', '/api/orders', { custid: cid, date: day, ref: 'API TEST', lines: [{ sku: 'LAMP-DESK', qty: 1, price: 45 }] })).body;
  const had = await stockOf();
  const pick = await call(A, 'GET', `/api/orders/${o2.id}/picking`);
  ok('picking list', pick.body.lines.length === 1 && pick.body.lines[0].leftqty === 1 && pick.body.lines[0].onhand === had.onhand && amountsIn(pick.body).length === 0, pick);
  const s2 = (await call(A, 'POST', `/api/orders/${o2.id}/ship`, { date: day, lines: [{ qty: 1 }] })).body;
  ok('nothing to pick', (await call(A, 'GET', `/api/orders/${o2.id}/picking`)).status === 422);
  ok('uninvoiced shipment isn\'t archived', (await call(A, 'POST', `/api/shipments/${s2.id}/archive`)).status === 422);
  const v2 = (await call(A, 'POST', `/api/shipments/${s2.id}/invoice`, { date: day })).body;
  ok('void with an amount refused', (await call(A, 'POST', `/api/invoices/${v2.id}/credit`, { kind: 'V', date: day, reason: 'x', goods: 1 })).body.field === 'goods');
  const voided = await call(A, 'POST', `/api/invoices/${v2.id}/credit`, { kind: 'V', date: day, reason: 'API test', restock: 'Y' });
  ok('voided', voided.status === 201 && voided.body.owed === 0 && voided.body.credited === v2.total && voided.body.credits[0].restock === 'Y', voided);
  const has = await stockOf();
  ok('goods back in stock', has.onhand === had.onhand && Math.abs(has.value - had.value) < 0.011, [had, has]);
  for (const where of [`invoices/${v2.id}`, `shipments/${s2.id}`, `orders/${o2.id}`]) {
    const gone = await call(A, 'POST', `/api/${where}/archive`);
    ok(`${where} archived`, gone.status === 200 && gone.body.active === 'N', gone);
  }
  const customerGone = await call(A, 'POST', `/api/customers/${cid}/archive`);
  ok('customer archived', customerGone.body.active === 'N', customerGone);
  ok('stocked item isn\'t archived', (await call(A, 'POST', `/api/items/${lamp.id}/archive`)).status === 422);
  ok('account in use isn\'t archived', (await call(A, 'POST', '/api/accounts/1000/archive')).status === 422);

  await units(admin, token2, day, vendor, first((await call(A, 'GET', '/api/customers')).body).id);
  await access(admin, day, vendor, lamp);
  await settings(admin);
  await mcp(admin, viewer, token2, day, vendor, lamp);
  await notes(admin, day, vendor, lamp);
  await companies(admin, day);
  await looks();
  const [sums] = await db.query(`SELECT (SELECT SUM(AMOUNT) FROM KLLINE) AS ALL_LINES,
    (SELECT SUM(VALUE) FROM KLSTOCK) - (SELECT SUM(AMOUNT) FROM KLLINE WHERE ACCTNO = 1200) AS STOCK,
    (SELECT SUM(TOTAL - PAID - CREDITED) FROM KLINV) - (SELECT SUM(AMOUNT) FROM KLLINE WHERE ACCTNO = 1100) AS OWED,
    (SELECT SUM(TOTAL - PAID) FROM KLBILL) + (SELECT SUM(AMOUNT) FROM KLLINE WHERE ACCTNO = 2000) AS WEOWE
    FROM SYSIBM.SYSDUMMY1`);
  ok('books tie out', Object.values(sums).every((v) => Number(v) === 0), sums);
  ok('sign out', (await call(A, 'DELETE', '/api/session')).status === 200 && (await call(A, 'GET', '/api/session')).status === 401);
  if (process.argv[2]) fs.writeFileSync(path.join(process.argv[2], 'samples.json'), JSON.stringify(samples));
}

async function start() {
  [home, second] = (await db.query("SELECT ID, LIBRARY FROM KLCOMP WHERE ACTIVE = 'Y' ORDER BY ID")).map((c) => ({ id: Number(c.id), library: c.library.trim() }));
  if (!home) throw new Error('There is no company yet. See company.sh');
  await db.within(home.library, main);
}

start().catch((error) => { console.error(error); process.exit(1); });
