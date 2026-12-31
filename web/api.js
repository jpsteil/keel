'use strict';
// Everything the REST API offers. Reads are SQL. Changes go through
// procedure KLAPI to the RPG service programs, which hold the rules.

const db = require('./db');
const auth = require('./auth');
const { Problem } = require('./problem');
const { text, number, date, lines, check, isDate } = require('./check');

const MOST = 500;
const routes = [];

// route('GET', '/things/:id', 'What it does', { needs, query, body }, run)
// needs: V=look, U=change, A=administer, S=a signed-in browser, or
// nothing at all for signing in
function route(method, path, about, options, run) {
  const pattern = new RegExp(`^${path.replace(/:(\w+)/g, '(?<$1>\\d{1,9})')}$`);
  routes.push({ method, path, about, needs: 'V', query: {}, body: null, ...options, pattern, run });
}

// ---- Reading ----------------------------------------------------

// Db2 gives every value as text. These are the ones that are numbers
const NUMBERS = new Set(`id custid vendid itemid orderid shipid rcptid poid invoiceid billid entryid
  creditlim taxrate terms price reorder onhand value cost qty shipped received total freight goods tax
  paid amount acctno balance need doneqty reverses reversedby notdue to30 to60 over60 count
  sum late`.split(/\s+/));

function tidy(row) {
  const out = {};
  for (const [name, value] of Object.entries(row)) {
    if (NUMBERS.has(name)) out[name] = value === null ? null : Number(value);
    else out[name] = typeof value === 'string' ? value.trimEnd() : value;
  }
  return out;
}

const read = async (sql, params = []) => (await db.query(sql, params)).map(tidy);

async function readOne(sql, params, what) {
  const [row] = await read(sql, params);
  if (!row) throw new Problem(404, `There is no ${what} ${params[0]}.`);
  return row;
}

// Conditions that apply only when asked for: [condition, value or true]
function where(...parts) {
  const used = parts.filter(([, value]) => value !== undefined && value !== '' && value !== false);
  return {
    sql: used.length ? `WHERE ${used.map(([sql]) => sql).join(' AND ')}` : '',
    params: used.flatMap(([sql, value]) => (sql.includes('?') ? Array(sql.split('?').length - 1).fill(value) : [])),
  };
}

const like = (value) => (value ? `%${value.replace(/[!%_]/g, '!$&')}%` : '');
const has = (column) => `UPPER(${column}) LIKE UPPER(CAST(? AS VARCHAR(90))) ESCAPE '!'`;

const SEARCH = { search: 'Part of the name' };
const ACTIVE = { active: 'Y for only active ones' };

// ---- Changing ---------------------------------------------------

// The RPG names that differ from the API's
const FIELDS = { ponumber: 'ref', vendref: 'ref', slip: 'ref', itemtype: 'type', custid: 'custid', goods: 'goods' };

async function change(user, action, body) {
  // Escaped, so the JSON itself is safe in any EBCDIC code page
  const json = JSON.stringify(body).replace(/[\u007f-\uffff]/g,
    (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`);
  if (json.length > 16000) throw new Problem(413, 'That is too long.');
  const [row] = await db.query('CALL KEEL.KLAPI(?, ?, ?)', [user.id, action, json]);
  const field = (row.field || '').trim().toLowerCase();
  const message = (row.message || '').trim();
  if (row.ok !== 'Y') {
    throw new Problem(422, message || 'Keel would not do that.', field.endsWith('date') ? 'date' : FIELDS[field] || field);
  }
  return { id: Number(row.id), message };
}

const CHANGED = { changed: text(26) };
const changedOr = (body) => {
  if (!/^\d{4}-\d{2}-\d{2}-\d{2}\.\d{2}\.\d{2}\.\d{6}$/.test(body.changed)) {
    throw new Problem(422, 'Send back changed as you read it, so nobody\'s change is lost.', 'changed');
  }
  return body;
};
const NEW = '0001-01-01-00.00.00.000000';
const YES_NO = { of: ['Y', 'N'], default: 'Y' };
const today = async () => (await db.query('SELECT CHAR(CURRENT DATE, ISO) AS TODAY FROM SYSIBM.SYSDUMMY1'))[0].today;

// Add and change, for what has a single record. Get gives it back
function savable(path, what, action, fields, get) {
  route('POST', path, `Add ${what}`, { needs: 'U', body: fields, made: true }, async ({ user, body }) => {
    const { id } = await change(user, action, { ...body, id: 0, changed: NEW });
    return get(id);
  });
  route('PUT', `${path}/:id`, `Change ${what}. Send every field`, { needs: 'U', body: { ...fields, ...CHANGED } },
    async ({ user, params, body }) => {
      await change(user, action, { ...changedOr(body), id: +params.id });
      return get(+params.id);
    });
}

// ---- Signing in -------------------------------------------------

const PERSON = (user) => ({ id: user.id, username: user.username, name: user.name, role: user.role });

route('POST', '/session', 'Sign in on the web page', {
  needs: '', cookie: 'start', body: { username: text(30, { required: true }), password: text(200, { required: true, raw: true }) },
}, async ({ body }) => ({ secret: await auth.signIn(body.username, body.password) }));

route('POST', '/password', 'Set a web password with a one-time code from an administrator', {
  needs: '', cookie: 'start',
  body: { username: text(30, { required: true }), code: text(20, { required: true }), password: text(200, { required: true, raw: true }) },
}, async ({ body }) => ({ secret: await auth.setPassword(body.username, body.code, body.password) }));

route('GET', '/session', 'Who you are', {}, async ({ user }) => ({ ...PERSON(user), today: await today() }));

route('DELETE', '/session', 'Sign out', { needs: 'S', cookie: 'end' }, async ({ user }) => {
  await auth.signOut(user);
  return {};
});

route('GET', '/tokens', 'Your tokens for programs', { needs: 'S' }, async ({ user }) => read(
  `SELECT ID, NAME, CHAR(DATE(CREATED), ISO) AS CREATED, CHAR(DATE(EXPIRES), ISO) AS EXPIRES
     FROM KEEL.KLSESS WHERE USERID = ? AND KIND = 'T' ORDER BY ID`, [user.id]));

route('POST', '/tokens', 'Make a token for a program. It is shown once, and lasts 180 days', {
  needs: 'S', body: { name: text(40, { required: true }) }, made: true,
}, async ({ user, body }) => ({ token: await auth.startSession(user.id, 'T', body.name, '180 DAYS') }));

route('DELETE', '/tokens/:id', 'Take back a token', { needs: 'S' }, async ({ user, params }) => {
  const gone = await db.change(
    'DELETE FROM KEEL.KLSESS WHERE ID = ? AND USERID = ? AND KIND = \'T\'', [+params.id, user.id]);
  if (gone !== 1) throw new Problem(404, 'You have no such token.');
  return {};
});

// ---- At a glance ------------------------------------------------

route('GET', '/summary', 'What needs doing, for the first page', {}, async () => {
  const [row] = await read(`SELECT
    (SELECT COUNT(*) FROM KEEL.KLORDER WHERE STATUS = 'O') AS ORDERSOPEN,
    (SELECT COUNT(*) FROM KEEL.KLORDER WHERE STATUS = 'H') AS ORDERSHELD,
    (SELECT COUNT(*) FROM KEEL.KLSHIP S LEFT JOIN KEEL.KLINV V ON V.SHIPID = S.ID WHERE V.ID IS NULL) AS TOINVOICE,
    (SELECT COALESCE(SUM(TOTAL - PAID), 0) FROM KEEL.KLINV) AS OWEDTOUS,
    (SELECT COALESCE(SUM(TOTAL - PAID), 0) FROM KEEL.KLINV WHERE DUEDATE < CURRENT DATE) AS OWEDTOUSLATE,
    (SELECT COUNT(*) FROM KEEL.KLPO WHERE STATUS = 'O') AS POSOPEN,
    (SELECT COUNT(*) FROM KEEL.KLRCPT R LEFT JOIN KEEL.KLBILL B ON B.RCPTID = R.ID WHERE B.ID IS NULL) AS TOBILL,
    (SELECT COALESCE(SUM(TOTAL - PAID), 0) FROM KEEL.KLBILL) AS WEOWE,
    (SELECT COALESCE(SUM(TOTAL - PAID), 0) FROM KEEL.KLBILL WHERE DUEDATE < CURRENT DATE) AS WEOWELATE,
    (SELECT COUNT(*) FROM KEEL.KLITEM I JOIN KEEL.KLSTOCK K ON K.ITEMID = I.ID
      WHERE I.ACTIVE = 'Y' AND K.ONHAND <= I.REORDER) AS LOWSTOCK,
    (SELECT COALESCE(SUM(VALUE), 0) FROM KEEL.KLSTOCK) AS STOCKVALUE,
    (SELECT COUNT(*) FROM KEEL.KLWORK WHERE STATUS IN ('O', 'I')) AS WORKOPEN,
    (SELECT COALESCE(SUM(AMOUNT), 0) FROM KEEL.KLLINE WHERE ACCTNO = 1000) AS CASH
    FROM SYSIBM.SYSDUMMY1`);
  return Object.fromEntries(Object.entries(row).map(([name, value]) => [name, Number(value)]));
});

// ---- Customers and vendors --------------------------------------

const CONTACT = {
  name: text(40), contact: text(40), phone: text(20), email: text(60),
  address: text(40), city: text(30), region: text(20), postcode: text(12),
};
const CONTACT_COLUMNS = 'ID, NAME, CONTACT, PHONE, EMAIL, ADDRESS, CITY, REGION, POSTCODE';

function partners(path, what, table, own, ownFields, action) {
  const columns = `${CONTACT_COLUMNS}, ${own}, ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED`;
  const get = (id) => readOne(`SELECT ${columns} FROM KEEL.${table} WHERE ID = ?`, [id], what);
  route('GET', path, `List ${what}s by name`, { query: { ...SEARCH, ...ACTIVE } }, ({ query }) => {
    const only = where([has('NAME'), like(query.search)], ['ACTIVE = \'Y\'', query.active === 'Y']);
    return read(`SELECT ${columns} FROM KEEL.${table} ${only.sql} ORDER BY UPPER(NAME), ID LIMIT ${MOST}`, only.params);
  });
  route('GET', `${path}/:id`, `One ${what}`, {}, ({ params }) => get(+params.id));
  savable(path, `a ${what}`, action, { ...CONTACT, ...ownFields, active: text(1, YES_NO) }, get);
}

partners('/customers', 'customer', 'KLCUST', 'CREDITLIM, TAXRATE',
  { creditlim: number(9, 2), taxrate: number(2, 3) }, 'cust.save');
partners('/vendors', 'vendor', 'KLVEND', 'TERMS', { terms: number(3, 0, { default: 30 }) }, 'vend.save');

// ---- Items, stock and parts -------------------------------------

const ITEM = `SELECT I.ID, I.SKU, I.NAME, I.UNIT, I.ITEMTYPE AS TYPE, I.PRICE, I.REORDER, I.ACTIVE,
    COALESCE(K.ONHAND, 0) AS ONHAND, COALESCE(K.VALUE, 0) AS VALUE,
    CASE WHEN K.ONHAND > 0 THEN DEC(ROUND(K.VALUE / K.ONHAND, 4), 13, 4) ELSE 0 END AS COST,
    I.CHANGEDBY, CHAR(I.CHANGED) AS CHANGED
  FROM KEEL.KLITEM I LEFT JOIN KEEL.KLSTOCK K ON K.ITEMID = I.ID`;
const getItem = (id) => readOne(`${ITEM} WHERE I.ID = ?`, [id], 'item');

route('GET', '/items', 'List items, with what is in stock', {
  query: { search: 'Part of the item or its name', ...ACTIVE, low: 'Y for only those to reorder', type: 'B=bought, M=made here' },
}, ({ query }) => {
  const only = where([`(${has('I.SKU')} OR ${has('I.NAME')})`, like(query.search)],
    ['I.ACTIVE = \'Y\'', query.active === 'Y' || query.low === 'Y'],
    ['K.ONHAND <= I.REORDER', query.low === 'Y'], ['I.ITEMTYPE = ?', query.type]);
  return read(`${ITEM} ${only.sql} ORDER BY I.SKU LIMIT ${MOST}`, only.params);
});
route('GET', '/items/:id', 'One item', {}, ({ params }) => getItem(+params.id));
savable('/items', 'an item', 'item.save', {
  sku: text(20), name: text(40), unit: text(6, { default: 'EA' }), type: text(1, { of: ['B', 'M'], default: 'B', about: 'B=bought, M=made here' }),
  price: number(9, 2), reorder: number(10, 3), active: text(1, YES_NO),
}, getItem);

route('GET', '/items/:id/movements', 'What went in and out of stock, newest first', {}, ({ params }) => read(
  `SELECT ID, CHAR(MOVEDATE, ISO) AS DATE, KIND, QTY, VALUE, REF, COALESCE(ENTRYID, 0) AS ENTRYID, MOVEDBY
     FROM KEEL.KLMOVE WHERE ITEMID = ? ORDER BY ID DESC LIMIT ${MOST}`, [+params.id]));

route('POST', '/items/:id/stock', 'Receive goods without an order (kind R), or adjust stock up or down (kind A)', {
  needs: 'U', body: {
    kind: text(1, { of: ['R', 'A'], required: true }), qty: number(10, 3), unitcost: number(9, 4),
    date: date({ required: true }), ref: text(20),
  },
}, async ({ user, params, body }) => {
  await change(user, 'item.stock', { ...body, id: +params.id });
  return getItem(+params.id);
});

const getParts = (id) => read(
  `SELECT P.ID AS ITEMID, P.SKU, P.NAME, B.QTY, COALESCE(K.ONHAND, 0) AS ONHAND
     FROM KEEL.KLBOM B JOIN KEEL.KLITEM P ON P.ID = B.PARTID
     LEFT JOIN KEEL.KLSTOCK K ON K.ITEMID = P.ID
    WHERE B.ITEMID = ? ORDER BY P.SKU`, [id]);
route('GET', '/items/:id/parts', 'What one of an item is made of', {}, ({ params }) => getParts(+params.id));
route('PUT', '/items/:id/parts', 'Replace an item\'s parts list', {
  needs: 'U', body: { lines: lines({ sku: text(20), qty: number(7, 4) }) },
}, async ({ user, params, body }) => {
  await change(user, 'bom.save', { id: +params.id, lines: body.lines.map((l) => ({ code: l.sku, qty: l.qty })) });
  return getParts(+params.id);
});

// ---- Sales orders and shipments ---------------------------------

const money = (qty, price) => `DEC(ROUND(${qty} * ${price}, 2), 13, 2)`;

const ORDER = `SELECT O.ID, O.CUSTID, C.NAME AS CUSTNAME, CHAR(O.ORDERDATE, ISO) AS DATE, O.PONUMBER AS REF,
    O.STATUS, O.TAXRATE,
    COALESCE((SELECT SUM(${money('L.QTY', 'L.PRICE')}) FROM KEEL.KLORDLN L WHERE L.ORDERID = O.ID), 0) AS TOTAL,
    O.CHANGEDBY, CHAR(O.CHANGED) AS CHANGED
  FROM KEEL.KLORDER O JOIN KEEL.KLCUST C ON C.ID = O.CUSTID`;

async function getOrder(id) {
  const order = await readOne(`${ORDER} WHERE O.ID = ?`, [id], 'order');
  order.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, L.QTY, L.PRICE, L.SHIPPED
       FROM KEEL.KLORDLN L JOIN KEEL.KLITEM I ON I.ID = L.ITEMID
      WHERE L.ORDERID = ? ORDER BY L.LINENO`, [id]);
  return order;
}

const asLines = (list, price) => list.map((l) => ({ code: l.sku, qty: l.qty, amount: l[price] }));

route('GET', '/orders', 'List sales orders, newest first', {
  query: { search: 'Part of the customer\'s name', status: 'O=open, H=on hold, S=shipped, X=cancelled' },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['O.STATUS = ?', query.status]);
  return read(`${ORDER} ${only.sql} ORDER BY O.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/orders/:id', 'One sales order and its lines', {}, ({ params }) => getOrder(+params.id));

const ORDER_BODY = {
  custid: number(9), date: date({ required: true }), ref: text(20),
  lines: lines({ sku: text(20), qty: number(10, 3), price: number(9, 2) }),
};
const orderBody = (body) => ({
  party: body.custid, date: body.date, ref: body.ref, changed: body.changed, lines: asLines(body.lines, 'price'),
});
route('POST', '/orders', 'Add a sales order. Over the credit limit, it is saved on hold', { needs: 'U', body: ORDER_BODY, made: true },
  async ({ user, body }) => getOrder((await change(user, 'order.save', { ...orderBody(body), id: 0, changed: NEW })).id));
route('PUT', '/orders/:id', 'Change a sales order nothing has shipped from', { needs: 'U', body: { ...ORDER_BODY, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'order.save', { ...orderBody(changedOr(body)), id: +params.id });
    return getOrder(+params.id);
  });
route('POST', '/orders/:id/cancel', 'Cancel what has not shipped', { needs: 'U' }, async ({ user, params }) => {
  await change(user, 'order.cancel', { id: +params.id });
  return getOrder(+params.id);
});
route('POST', '/orders/:id/release', 'Take an order off credit hold', { needs: 'A' }, async ({ user, params }) => {
  await change(user, 'order.release', { id: +params.id });
  return getOrder(+params.id);
});

const SHIP = `SELECT S.ID, S.ORDERID, C.ID AS CUSTID, C.NAME AS CUSTNAME, CHAR(S.SHIPDATE, ISO) AS DATE, S.CARRIER,
    S.TRACKING, S.FREIGHT, COALESCE(V.ID, 0) AS INVOICEID, S.SHIPPEDBY
  FROM KEEL.KLSHIP S JOIN KEEL.KLORDER O ON O.ID = S.ORDERID
  JOIN KEEL.KLCUST C ON C.ID = O.CUSTID LEFT JOIN KEEL.KLINV V ON V.SHIPID = S.ID`;

async function getShipment(id) {
  const ship = await readOne(`${SHIP} WHERE S.ID = ?`, [id], 'shipment');
  ship.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, N.QTY, L.PRICE
       FROM KEEL.KLSHIPLN N JOIN KEEL.KLORDLN L ON L.ORDERID = N.ORDERID AND L.LINENO = N.LINENO
       JOIN KEEL.KLITEM I ON I.ID = L.ITEMID
      WHERE N.SHIPID = ? ORDER BY N.LINENO`, [id]);
  return ship;
}

route('POST', '/orders/:id/ship', 'Ship some or all of an order. Lines go with the order\'s, in the same order', {
  needs: 'U', made: true, body: {
    date: date({ required: true }), carrier: text(20), tracking: text(30), freight: number(7, 2),
    lines: lines({ qty: number(10, 3) }),
  },
}, async ({ user, params, body }) => getShipment((await change(user, 'ship.post', { ...body, id: +params.id })).id));

route('GET', '/shipments', 'List shipments, newest first', { query: { todo: 'Y for only those to invoice' } }, ({ query }) =>
  read(`${SHIP} ${query.todo === 'Y' ? 'WHERE V.ID IS NULL' : ''} ORDER BY S.ID DESC LIMIT ${MOST}`));
route('GET', '/shipments/:id', 'One shipment and its lines', {}, ({ params }) => getShipment(+params.id));

// ---- Invoices ---------------------------------------------------

const INVOICE = `SELECT V.ID, V.CUSTID, C.NAME AS CUSTNAME, V.SHIPID, S.ORDERID, CHAR(V.INVDATE, ISO) AS DATE,
    CHAR(V.DUEDATE, ISO) AS DUE, CASE WHEN V.PAID < V.TOTAL AND V.DUEDATE < CURRENT DATE THEN 1 ELSE 0 END AS LATE,
    V.GOODS, V.FREIGHT, V.TAX, V.TOTAL, V.PAID, COALESCE(V.ENTRYID, 0) AS ENTRYID, V.POSTEDBY
  FROM KEEL.KLINV V JOIN KEEL.KLCUST C ON C.ID = V.CUSTID JOIN KEEL.KLSHIP S ON S.ID = V.SHIPID`;
const PAYMENTS = (table, column) => `SELECT ID, CHAR(PAYDATE, ISO) AS DATE, AMOUNT, REF, ENTRYID, POSTEDBY
  FROM KEEL.${table} WHERE ${column} = ? ORDER BY ID`;
const PAY = { date: date({ required: true }), amount: number(9, 2), ref: text(20) };

async function getInvoice(id) {
  const invoice = await readOne(`${INVOICE} WHERE V.ID = ?`, [id], 'invoice');
  invoice.lines = (await getShipment(invoice.shipid)).lines;
  invoice.payments = await read(PAYMENTS('KLPAY', 'INVID'), [id]);
  return invoice;
}

route('POST', '/shipments/:id/invoice', 'Invoice a shipment. It is due in 30 days', {
  needs: 'U', made: true, body: { date: date({ required: true }) },
}, async ({ user, params, body }) => getInvoice((await change(user, 'inv.post', { ...body, id: +params.id })).id));

route('GET', '/invoices', 'List invoices, newest first', {
  query: { search: 'Part of the customer\'s name', todo: 'Y for only unpaid ones' },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['V.PAID < V.TOTAL', query.todo === 'Y']);
  return read(`${INVOICE} ${only.sql} ORDER BY V.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/invoices/:id', 'One invoice, its lines and payments', {}, ({ params }) => getInvoice(+params.id));
route('POST', '/invoices/:id/payments', 'Take a payment, up to what is owed', { needs: 'U', body: PAY },
  async ({ user, params, body }) => {
    await change(user, 'inv.pay', { ...body, id: +params.id });
    return getInvoice(+params.id);
  });

const AGED = (table, partner, column) => `WITH OWED AS (
    SELECT ${column} AS PARTY, TOTAL - PAID AS AMOUNT, DAYS(CURRENT DATE) - DAYS(DUEDATE) AS LATE
      FROM KEEL.${table} WHERE PAID < TOTAL)
  SELECT P.ID, P.NAME,
         SUM(CASE WHEN O.LATE <= 0 THEN O.AMOUNT ELSE 0 END) AS NOTDUE,
         SUM(CASE WHEN O.LATE BETWEEN 1 AND 30 THEN O.AMOUNT ELSE 0 END) AS TO30,
         SUM(CASE WHEN O.LATE BETWEEN 31 AND 60 THEN O.AMOUNT ELSE 0 END) AS TO60,
         SUM(CASE WHEN O.LATE > 60 THEN O.AMOUNT ELSE 0 END) AS OVER60,
         SUM(O.AMOUNT) AS TOTAL
    FROM OWED O JOIN KEEL.${partner} P ON P.ID = O.PARTY
   GROUP BY P.ID, P.NAME ORDER BY P.NAME, P.ID`;
route('GET', '/receivables', 'What each customer owes, by days late', {}, () => read(AGED('KLINV', 'KLCUST', 'CUSTID')));

// ---- Purchase orders, receipts and bills ------------------------

const PO = `SELECT O.ID, O.VENDID, C.NAME AS VENDNAME, CHAR(O.ORDERDATE, ISO) AS DATE, O.VENDREF AS REF, O.STATUS,
    COALESCE((SELECT SUM(${money('L.QTY', 'L.COST')}) FROM KEEL.KLPOLN L WHERE L.POID = O.ID), 0) AS TOTAL,
    O.CHANGEDBY, CHAR(O.CHANGED) AS CHANGED
  FROM KEEL.KLPO O JOIN KEEL.KLVEND C ON C.ID = O.VENDID`;

async function getPo(id) {
  const po = await readOne(`${PO} WHERE O.ID = ?`, [id], 'purchase order');
  po.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, L.QTY, L.COST, L.RECEIVED
       FROM KEEL.KLPOLN L JOIN KEEL.KLITEM I ON I.ID = L.ITEMID
      WHERE L.POID = ? ORDER BY L.LINENO`, [id]);
  return po;
}

route('GET', '/purchase-orders', 'List purchase orders, newest first', {
  query: { search: 'Part of the vendor\'s name', status: 'O=open, R=received, X=cancelled' },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['O.STATUS = ?', query.status]);
  return read(`${PO} ${only.sql} ORDER BY O.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/purchase-orders/:id', 'One purchase order and its lines', {}, ({ params }) => getPo(+params.id));

const PO_BODY = {
  vendid: number(9), date: date({ required: true }), ref: text(20),
  lines: lines({ sku: text(20), qty: number(10, 3), cost: number(7, 4) }),
};
const poBody = (body) => ({
  party: body.vendid, date: body.date, ref: body.ref, changed: body.changed, lines: asLines(body.lines, 'cost'),
});
route('POST', '/purchase-orders', 'Add a purchase order', { needs: 'U', body: PO_BODY, made: true },
  async ({ user, body }) => getPo((await change(user, 'po.save', { ...poBody(body), id: 0, changed: NEW })).id));
route('PUT', '/purchase-orders/:id', 'Change a purchase order nothing has come from', { needs: 'U', body: { ...PO_BODY, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'po.save', { ...poBody(changedOr(body)), id: +params.id });
    return getPo(+params.id);
  });
route('POST', '/purchase-orders/:id/cancel', 'Cancel what has not come', { needs: 'U' }, async ({ user, params }) => {
  await change(user, 'po.cancel', { id: +params.id });
  return getPo(+params.id);
});

const RECEIPT = `SELECT R.ID, R.POID, C.ID AS VENDID, C.NAME AS VENDNAME, CHAR(R.RCPTDATE, ISO) AS DATE, R.SLIP AS REF,
    COALESCE((SELECT SUM(N.COST) FROM KEEL.KLRCPTLN N WHERE N.RCPTID = R.ID), 0) AS GOODS,
    COALESCE(B.ID, 0) AS BILLID, R.RECEIVEDBY
  FROM KEEL.KLRCPT R JOIN KEEL.KLPO O ON O.ID = R.POID
  JOIN KEEL.KLVEND C ON C.ID = O.VENDID LEFT JOIN KEEL.KLBILL B ON B.RCPTID = R.ID`;

async function getReceipt(id) {
  const receipt = await readOne(`${RECEIPT} WHERE R.ID = ?`, [id], 'receipt');
  receipt.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, N.QTY, L.COST
       FROM KEEL.KLRCPTLN N JOIN KEEL.KLPOLN L ON L.POID = N.POID AND L.LINENO = N.LINENO
       JOIN KEEL.KLITEM I ON I.ID = L.ITEMID
      WHERE N.RCPTID = ? ORDER BY N.LINENO`, [id]);
  return receipt;
}

route('POST', '/purchase-orders/:id/receive', 'Receive some or all of an order. Lines go with the order\'s, in the same order', {
  needs: 'U', made: true, body: { date: date({ required: true }), ref: text(20), lines: lines({ qty: number(10, 3) }) },
}, async ({ user, params, body }) => getReceipt((await change(user, 'rcpt.post', { ...body, id: +params.id })).id));

route('GET', '/receipts', 'List receipts, newest first', { query: { todo: 'Y for only those without a bill' } }, ({ query }) =>
  read(`${RECEIPT} ${query.todo === 'Y' ? 'WHERE B.ID IS NULL' : ''} ORDER BY R.ID DESC LIMIT ${MOST}`));
route('GET', '/receipts/:id', 'One receipt and its lines', {}, ({ params }) => getReceipt(+params.id));

const BILL = `SELECT V.ID, V.VENDID, C.NAME AS VENDNAME, V.RCPTID, R.POID, V.VENDREF AS REF,
    CHAR(V.BILLDATE, ISO) AS DATE, CHAR(V.DUEDATE, ISO) AS DUE,
    CASE WHEN V.PAID < V.TOTAL AND V.DUEDATE < CURRENT DATE THEN 1 ELSE 0 END AS LATE,
    V.GOODS, V.FREIGHT, V.TOTAL, V.PAID, COALESCE(V.ENTRYID, 0) AS ENTRYID, V.POSTEDBY
  FROM KEEL.KLBILL V JOIN KEEL.KLVEND C ON C.ID = V.VENDID JOIN KEEL.KLRCPT R ON R.ID = V.RCPTID`;

async function getBill(id) {
  const bill = await readOne(`${BILL} WHERE V.ID = ?`, [id], 'bill');
  bill.lines = (await getReceipt(bill.rcptid)).lines;
  bill.payments = await read(PAYMENTS('KLVPAY', 'BILLID'), [id]);
  return bill;
}

route('POST', '/receipts/:id/bill', 'Enter the vendor\'s bill for a receipt. Ref is their number', {
  needs: 'U', made: true,
  body: { ref: text(20), date: date({ required: true }), goods: number(9, 2), freight: number(7, 2) },
}, async ({ user, params, body }) => getBill((await change(user, 'bill.post', {
  id: +params.id, ref: body.ref, date: body.date, amount: body.goods, freight: body.freight })).id));

route('GET', '/bills', 'List bills, newest first', {
  query: { search: 'Part of the vendor\'s name', todo: 'Y for only unpaid ones' },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['V.PAID < V.TOTAL', query.todo === 'Y']);
  return read(`${BILL} ${only.sql} ORDER BY V.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/bills/:id', 'One bill, its lines and payments', {}, ({ params }) => getBill(+params.id));
route('POST', '/bills/:id/payments', 'Record a payment, up to what is owed', { needs: 'U', body: PAY },
  async ({ user, params, body }) => {
    await change(user, 'bill.pay', { ...body, id: +params.id });
    return getBill(+params.id);
  });
route('GET', '/payables', 'What we owe each vendor, by days late', {}, () => read(AGED('KLBILL', 'KLVEND', 'VENDID')));

// ---- Work orders ------------------------------------------------

const WORK = `SELECT W.ID, W.ITEMID, I.SKU, I.NAME, W.QTY, CHAR(W.DUEDATE, ISO) AS DATE, W.STATUS, W.DONEQTY, W.COST,
    W.CHANGEDBY, CHAR(W.CHANGED) AS CHANGED
  FROM KEEL.KLWORK W JOIN KEEL.KLITEM I ON I.ID = W.ITEMID`;

async function getWork(id) {
  const work = await readOne(`${WORK} WHERE W.ID = ?`, [id], 'work order');
  work.parts = await read(
    `SELECT P.ID AS ITEMID, P.SKU, P.NAME, T.NEED, COALESCE(K.ONHAND, 0) AS ONHAND
       FROM KEEL.KLWORKPT T JOIN KEEL.KLITEM P ON P.ID = T.PARTID
       LEFT JOIN KEEL.KLSTOCK K ON K.ITEMID = P.ID
      WHERE T.WORKID = ? ORDER BY P.SKU`, [id]);
  return work;
}

route('GET', '/work-orders', 'List work orders, newest first', { query: { todo: 'Y for only unfinished ones' } }, ({ query }) =>
  read(`${WORK} ${query.todo === 'Y' ? 'WHERE W.STATUS IN (\'O\', \'I\')' : ''} ORDER BY W.ID DESC LIMIT ${MOST}`));
route('GET', '/work-orders/:id', 'One work order and its parts', {}, ({ params }) => getWork(+params.id));
route('POST', '/work-orders', 'Add a work order. Date is when it is due', {
  needs: 'U', made: true, body: { sku: text(20), qty: number(10, 3), date: date({ required: true }) },
}, async ({ user, body }) => getWork((await change(user, 'work.add', body)).id));
for (const [name, about, fields] of [
  ['issue', 'Take all the parts out of stock, or none if any is short', { date: date({ required: true }) }],
  ['finish', 'Put what was made into stock', { qty: number(10, 3), date: date({ required: true }) }],
  ['cancel', 'Cancel it, before its parts are issued', null],
]) {
  route('POST', `/work-orders/:id/${name}`, about, { needs: 'U', body: fields }, async ({ user, params, body }) => {
    await change(user, `work.${name}`, { ...body, id: +params.id });
    return getWork(+params.id);
  });
}

// ---- Accounting -------------------------------------------------

const ACCOUNT = `SELECT ACCTNO, NAME, ACCTTYPE AS TYPE, ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED FROM KEEL.KLACCT`;
const getAccount = (id) => readOne(`${ACCOUNT} WHERE ACCTNO = ?`, [id], 'account');
const ACCOUNT_BODY = {
  acctno: number(4), name: text(40), type: text(1, { of: ['A', 'L', 'E', 'I', 'X'], required: true, about: 'A=asset, L=liability, E=equity, I=income, X=expense' }), active: text(1, YES_NO),
};

route('GET', '/accounts', 'List accounts', { query: { search: 'Part of the number or name', ...ACTIVE } }, ({ query }) => {
  const only = where([`(${has('NAME')} OR CHAR(ACCTNO) LIKE ? ESCAPE '!')`, like(query.search)], ['ACTIVE = \'Y\'', query.active === 'Y']);
  return read(`${ACCOUNT} ${only.sql} ORDER BY ACCTNO`, only.params);
});
route('GET', '/accounts/:id', 'One account', {}, ({ params }) => getAccount(+params.id));
route('POST', '/accounts', 'Add an account', { needs: 'U', body: ACCOUNT_BODY, made: true }, async ({ user, body }) => {
  await change(user, 'acct.add', { ...body, changed: NEW });
  return getAccount(body.acctno);
});
const { acctno, ...ACCOUNT_CHANGE } = ACCOUNT_BODY;
route('PUT', '/accounts/:id', 'Change an account. Send every field', { needs: 'U', body: { ...ACCOUNT_CHANGE, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'acct.save', { ...changedOr(body), acctno: +params.id });
    return getAccount(+params.id);
  });

const ENTRY = `SELECT E.ID, CHAR(E.ENTRYDATE, ISO) AS DATE, E.DESCR, E.SOURCE, COALESCE(E.REVERSES, 0) AS REVERSES,
    COALESCE((SELECT MAX(R.ID) FROM KEEL.KLENTRY R WHERE R.REVERSES = E.ID), 0) AS REVERSEDBY, E.POSTEDBY,
    COALESCE((SELECT SUM(L.AMOUNT) FROM KEEL.KLLINE L WHERE L.ENTRYID = E.ID AND L.AMOUNT > 0), 0) AS TOTAL
  FROM KEEL.KLENTRY E`;

async function getEntry(id) {
  const entry = await readOne(`${ENTRY} WHERE E.ID = ?`, [id], 'journal entry');
  entry.lines = await read(
    `SELECT L.ACCTNO, A.NAME, L.AMOUNT FROM KEEL.KLLINE L JOIN KEEL.KLACCT A ON A.ACCTNO = L.ACCTNO
      WHERE L.ENTRYID = ? ORDER BY L.LINENO`, [id]);
  return entry;
}

route('GET', '/entries', 'List journal entries, newest first', { query: { account: 'Only those on this account' } }, ({ query }) => {
  const only = where(['E.ID IN (SELECT ENTRYID FROM KEEL.KLLINE WHERE ACCTNO = ?)',
    query.account && /^\d{1,4}$/.test(query.account) ? +query.account : query.account && 0]);
  return read(`${ENTRY} ${only.sql} ORDER BY E.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/entries/:id', 'One journal entry. Amounts above 0 are debits, below 0 credits', {}, ({ params }) => getEntry(+params.id));
route('POST', '/entries', 'Post a journal entry. Each line has a debit or a credit', {
  needs: 'U', made: true, body: {
    date: date({ required: true }), descr: text(50),
    lines: lines({ acctno: number(4, 0, { required: 'Type an account.' }), debit: number(9, 2), credit: number(9, 2) }),
  },
}, async ({ user, body }) => {
  const list = body.lines.map((line, i) => {
    if (line.debit < 0 || line.credit < 0 || (line.debit > 0) === (line.credit > 0)) {
      throw new Problem(422, 'Type a debit or a credit, above 0.', `line${i + 1}`);
    }
    return { code: String(line.acctno), amount: line.debit || -line.credit };
  });
  return getEntry((await change(user, 'entry.post', { date: body.date, descr: body.descr, lines: list })).id);
});
route('POST', '/entries/:id/reverse', 'Post the opposite of an entry made by hand', {
  needs: 'U', made: true, body: { date: date({ required: true }) },
}, async ({ user, params, body }) => getEntry((await change(user, 'entry.reverse', { ...body, id: +params.id })).id));

route('GET', '/balances', 'Trial balance: each account\'s balance at the end of a day', { query: { date: 'The day, today if left out' } },
  async ({ query }) => {
    if (query.date && !isDate(query.date)) throw new Problem(422, 'Type a date as YYYY-MM-DD.', 'date');
    return read(
      `SELECT A.ACCTNO, A.NAME, A.ACCTTYPE AS TYPE, SUM(L.AMOUNT) AS BALANCE
         FROM KEEL.KLLINE L JOIN KEEL.KLENTRY E ON E.ID = L.ENTRYID JOIN KEEL.KLACCT A ON A.ACCTNO = L.ACCTNO
        WHERE E.ENTRYDATE <= ? GROUP BY A.ACCTNO, A.NAME, A.ACCTTYPE HAVING SUM(L.AMOUNT) <> 0 ORDER BY A.ACCTNO`,
      [query.date || await today()]);
  });

// ---- Users ------------------------------------------------------

const USER = `SELECT U.ID, U.USERNAME, U.NAME, U.ROLE, COALESCE(U.IBMIUSER, '') AS IBMIUSER, U.ACTIVE,
    CASE WHEN P.PWHASH <> '' THEN 'Y' ELSE 'N' END AS WEB, U.CHANGEDBY, CHAR(U.CHANGED) AS CHANGED
  FROM KEEL.KLUSER U LEFT JOIN KEEL.KLWEBPW P ON P.USERID = U.ID`;
const getUser = (id) => readOne(`${USER} WHERE U.ID = ?`, [id], 'user');
const USER_BODY = {
  username: text(30), name: text(40), role: text(1, { of: ['A', 'U', 'V'], required: true }), ibmiuser: text(10), active: text(1, YES_NO),
};

route('GET', '/users', 'List Keel users', { needs: 'A' }, () => read(`${USER} ORDER BY U.USERNAME`));
route('GET', '/users/:id', 'One Keel user', { needs: 'A' }, ({ params }) => getUser(+params.id));
route('POST', '/users', 'Add a Keel user', { needs: 'A', body: USER_BODY, made: true },
  async ({ user, body }) => getUser((await change(user, 'user.save', { ...body, id: 0, changed: NEW })).id));
route('PUT', '/users/:id', 'Change a Keel user. Send every field', { needs: 'A', body: { ...USER_BODY, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'user.save', { ...changedOr(body), id: +params.id });
    return getUser(+params.id);
  });
route('POST', '/users/:id/code', 'Make a one-time code for setting a web password', { needs: 'A', made: true },
  async ({ user, params }) => ({ code: (await change(user, 'user.code', { id: +params.id })).message }));

// ---- What there is, as OpenAPI ----------------------------------

// What the fields mean, where the name alone doesn't say
const ABOUT = {
  creditlim: 'Credit limit. 0 means no credit', taxrate: 'Sales tax, in percent', terms: 'Days we have to pay a bill',
  region: 'State or region', active: 'Y or N', unit: 'Such as EA', reorder: 'Low when stock is at or under this',
  custid: 'Customer id', vendid: 'Vendor id', sku: 'Item code, such as LAMP-DESK', ref: 'Their number, or another reference',
  changed: 'As it was read', acctno: 'Account number, 1000 to 9999', descr: 'What it is for',
  goods: 'What the bill charges for goods, without freight', price: 'Price of each', cost: 'Cost of each',
  unitcost: 'Cost of each, when adding. The average if left out', role: 'A=administrator, U=user, V=view only',
  kind: 'R=received without an order, A=adjusted. A quantity below 0 takes away',
};
const describeField = (name, f) => f.about || ABOUT[name];

const TYPES = {
  text: (f) => ({ type: 'string', maxLength: f.max, ...(f.of && { enum: f.of }) }),
  number: () => ({ type: 'number' }),
  date: () => ({ type: 'string', format: 'date' }),
  lines: (f) => ({ type: 'array', maxItems: 40, items: schema(f.fields) }),
};
function schema(fields) {
  const required = Object.keys(fields).filter((name) => fields[name].required);
  return {
    type: 'object', additionalProperties: false,
    properties: Object.fromEntries(Object.entries(fields).map(([name, f]) => [name, {
      ...TYPES[f.kind](f), ...(describeField(name, f) && { description: describeField(name, f) }),
    }])),
    ...(required.length && { required }),
  };
}

function describe() {
  const paths = {};
  for (const r of routes) {
    const path = r.path.replace(/:(\w+)/g, '{$1}');
    paths[path] ??= {};
    paths[path][r.method.toLowerCase()] = {
      summary: r.about,
      parameters: [
        ...(path.includes('{id}') ? [{ name: 'id', in: 'path', required: true, schema: { type: 'integer' } }] : []),
        ...Object.entries(r.query).map(([name, about]) => ({ name, in: 'query', description: about, schema: { type: 'string' } })),
      ],
      ...(r.body && { requestBody: { required: true, content: { 'application/json': { schema: schema(r.body) } } } }),
      responses: {
        [r.made ? 201 : 200]: { description: 'Done' },
        ...(r.body && { 422: { description: 'What is wrong, as {message, field}' } }),
      },
      ...(r.needs === '' && { security: [] }),
    };
  }
  return {
    openapi: '3.1.0',
    info: { title: 'Keel', version: '1.0.0', description: 'Send a token from your account page as: Authorization: Bearer keel_...' },
    servers: [{ url: '/api' }],
    components: { securitySchemes: { token: { type: 'http', scheme: 'bearer' } } },
    security: [{ token: [] }],
    paths,
  };
}

// ---- Running a route --------------------------------------------

function mustBeAllowed(needs, user) {
  if (!needs) return;
  if (!user) throw new Problem(401, 'Sign in first.');
  if (needs === 'S' && user.kind !== 'S') throw new Problem(403, 'Do this on the web page, not with a token.');
  if (needs === 'U' && user.role === 'V') throw new Problem(403, 'You may look, but not change anything.');
  if (needs === 'A' && user.role !== 'A') throw new Problem(403, 'Only a Keel administrator may do this.');
}

// Every call comes through here, from the REST API and from MCP
function perform(route, user, path, query, body) {
  mustBeAllowed(route.needs, user);
  for (const name of Object.keys(query)) {
    if (!Object.hasOwn(route.query, name)) throw new Problem(422, `There is no option called ${name.slice(0, 40)}.`);
    if (query[name].length > 40) throw new Problem(422, 'Search for something shorter.', name);
  }
  return route.run({ user, query, params: route.pattern.exec(path).groups || {}, body: check(route.body || {}, body) });
}

module.exports = { routes, describe, schema, mustBeAllowed, perform };
