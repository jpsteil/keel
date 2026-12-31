'use strict';
// Tries the whole API against the real Db2 and RPG on IBM i:
//   node test/live.js [folder to save sample answers in]
// with KEEL_LIB set, if Keel's library isn't KEEL.
// It runs its own server on another port, as temporary Keel users that it
// removes at the end. The orders it makes stay, with Ref "API TEST".

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const db = require('../db');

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
async function newUser(role) {
  const username = `test.${random().slice(0, 10)}`;
  await db.change('INSERT INTO KLUSER (USERNAME, NAME, ROLE, CHANGEDBY) VALUES (?, ?, ?, ?)', [username, 'API test', role, 'api test']);
  const [{ id }] = await db.query('SELECT ID FROM KLUSER WHERE USERNAME = ?', [username]);
  const user = { id: Number(id), username, password: random() };
  made.push(user);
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
const made = [];

async function main() {
  const server = spawn(process.execPath, [path.join(__dirname, '..', 'server.js')], { env: { ...process.env, KEEL_PORT: String(PORT) }, stdio: ['ignore', 'pipe', 'inherit'] });
  try {
    await new Promise((resolve, reject) => { server.stdout.once('data', resolve); server.once('exit', () => reject(new Error('The server did not start'))); });
    await tests();
  } finally {
    server.kill();
    for (const { id } of made) {
      await db.change('DELETE FROM KLSESS WHERE USERID = ?', [id]);
      await db.change('DELETE FROM KLWEBPW WHERE USERID = ?', [id]);
      await db.change('DELETE FROM KLUSER WHERE ID = ? AND CHANGEDBY = ?', [id, 'api test']);
    }
  }
  console.log(`${passed} passed, ${failed} failed`);
  process.exit(failed ? 1 : 0);
}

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
  ok('viewer\'s tools', seen.join() === 'overview,find,get', seen);
  await good('find', { what: 'items' }, (r) => r.rows.length > 3, asViewer);
  for (const [name, args] of [['add_customer', { name: 'No' }], ['change_customer', { id: 1, name: 'No' }], ['ship_order', { id: 1, date: day }]]) {
    await refused(name, args, 'You may look', asViewer);
  }

  // Looking
  await good('overview', {}, (r) => r.you.username === admin.username && r.you.today === day && r.stockvalue > 0);
  for (const what of ['customers', 'vendors', 'items', 'orders', 'shipments', 'invoices', 'receivables', 'purchase_orders', 'receipts', 'bills', 'payables', 'work_orders', 'accounts', 'journal_entries', 'trial_balance']) {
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
  await good('ship_order', { id: order.id, date: day, lines: [{ sku: 'LAMP-DESK', qty: 2.5 }] }, (r) => r.lines.map((l) => l.qty).join() === '2,0.5');
  const ship = await good('ship_order', { id: order.id, date: day }, (r) => r.lines.length === 1 && r.lines[0].qty === 0.5);
  const invoice = await good('invoice_shipment', { id: ship.id, date: day }, (r) => r.total === 21);
  await refused('take_payment', { id: invoice.id, date: day, amount: 22 }, 'amount');
  await good('take_payment', { id: invoice.id, date: day, amount: 21, ref: 'API TEST' }, (r) => r.paid === 21);
  await refused('set_parts', { id: lamp.id }, 'at least one line');
  const work = await good('add_work_order', { sku: 'BENCH-OAK', qty: 1, date: day }, (r) => r.status === 'O');
  await good('cancel_work_order', { id: work.id }, (r) => r.status === 'X');
  const entry = await good('post_journal_entry', { date: day, descr: 'API test', lines: [{ acctno: 6300, debit: 1 }, { acctno: 1000, credit: 1 }] }, (r) => r.total === 1);
  await good('reverse_journal_entry', { id: entry.id, date: day }, (r) => r.reverses === entry.id);
  await good('change_customer', { id: c.id, active: 'N' }, (r) => r.active === 'N');
}

async function tests() {
  // Without signing in
  for (const where of ['/', '/app.js', '/style.css', '/keel.svg']) ok(`file ${where}`, (await fetch(base + where)).status === 200);
  ok('no other files', (await fetch(`${base}/../server.js`)).status === 404 && (await fetch(`${base}/%2e%2e/auth.js`)).status === 404);
  ok('needs signing in', (await call({}, 'GET', '/api/customers')).status === 401);
  ok('made-up token refused', (await call({ Authorization: `Bearer keel_${'0'.repeat(64)}` }, 'GET', '/api/customers')).status === 401);
  ok('openapi', (await call({}, 'GET', '/api/openapi.json')).body.openapi === '3.1.0');

  const admin = await newUser('A');
  const viewer = await newUser('V');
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
    for (const name of ['customers', 'vendors', 'items', 'orders', 'shipments', 'invoices', 'purchase-orders', 'receipts', 'bills', 'work-orders', 'accounts', 'entries', 'users']) {
      const list = await keep(`/${name}`);
      ok(`${name} listed`, list.length > 0, list);
      for (const row of list.slice(0, 6)) {
        const one = await keep(`/${name}/${row.id ?? row.acctno}`);
        for (const [key, value] of Object.entries(row)) ok(`${name} ${key} the same`, JSON.stringify(one[key]) === JSON.stringify(value), [one[key], value]);
      }
    }
    for (const item of samples['/items']) { await keep(`/items/${item.id}/movements`); await keep(`/items/${item.id}/parts`); }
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

  // The customer has orders, so it stays, but out of the way
  const { id: _id, changedby: _by, ...last } = (await call(A, 'GET', `/api/customers/${cid}`)).body;
  ok('customer made inactive', (await call(A, 'PUT', `/api/customers/${cid}`, { ...last, active: 'N' })).body.active === 'N');

  await mcp(admin, viewer, token2, day, vendor, lamp);
  await looks();
  const [sums] = await db.query(`SELECT (SELECT SUM(AMOUNT) FROM KLLINE) AS ALL_LINES,
    (SELECT SUM(VALUE) FROM KLSTOCK) - (SELECT SUM(AMOUNT) FROM KLLINE WHERE ACCTNO = 1200) AS STOCK,
    (SELECT SUM(TOTAL - PAID) FROM KLINV) - (SELECT SUM(AMOUNT) FROM KLLINE WHERE ACCTNO = 1100) AS OWED,
    (SELECT SUM(TOTAL - PAID) FROM KLBILL) + (SELECT SUM(AMOUNT) FROM KLLINE WHERE ACCTNO = 2000) AS WEOWE
    FROM SYSIBM.SYSDUMMY1`);
  ok('books tie out', Object.values(sums).every((v) => Number(v) === 0), sums);
  ok('sign out', (await call(A, 'DELETE', '/api/session')).status === 200 && (await call(A, 'GET', '/api/session')).status === 401);
  if (process.argv[2]) fs.writeFileSync(path.join(process.argv[2], 'samples.json'), JSON.stringify(samples));
}

main().catch((error) => { console.error(error); process.exit(1); });
