'use strict';
// Everything the REST API offers. Reads are SQL. Changes go through
// procedure KLAPI to the RPG service programs, which hold the rules.

const db = require('./db');
const auth = require('./auth');
const { Problem } = require('./problem');
const { text, number, date, lines, list, check, isDate } = require('./check');
const { listing, QUERY } = require('./lists');

const MOST = 500;
const routes = [];

// route('GET', '/things/:id', 'What it does', { needs, hide, query, body }, run)
// needs: the rights it takes, with a space between, ANYONE who is signed
//        in, or NOBODY for signing in. It has to be said, so that none is
//        open by mistake
// hide:  the amounts in it, and the right to see each
// longest: how long an option may be, if more than 40
// browser: only for a signed-in browser, not for a token
const NOBODY = 'nobody';
const ANYONE = '';
function route(method, path, about, options, run) {
  if (options.needs === undefined) throw new Error(`Say which rights ${method} ${path} needs`);
  const pattern = new RegExp(`^${path.replace(/:(\w+)/g, '(?<$1>\\d{1,9})')}$`);
  routes.push({ method, path, about, hide: {}, query: {}, body: null, ...options, pattern, run });
}

// ---- Amounts, and who sees them ---------------------------------

const hidden = (right, names) => Object.fromEntries(names.split(' ').map((name) => [name, right]));
const HIDE = {
  customer: hidden('money.credit', 'creditlim'),
  item: { ...hidden('money.price', 'price'), ...hidden('money.cost', 'cost value unitcost') },
  sale: hidden('money.price', 'price total freight goods tax paid credited owed amount refund'),
  buy: hidden('money.cost', 'cost total freight goods paid owed amount'),
  work: hidden('money.cost', 'cost'),
  entry: hidden('money.books', 'total amount balance debit credit'),
};

// ---- Reading ----------------------------------------------------

// Db2 gives every value as text. These are the ones that are numbers
const NUMBERS = new Set(`id custid vendid itemid orderid shipid rcptid poid invoiceid billid entryid
  creditlim taxrate terms price reorder onhand value cost qty shipped received total freight goods tax
  paid amount acctno balance need doneqty reverses reversedby notdue to30 to60 over60 count
  sum late invdays credited owed refund userid roleid seq invid leftqty
  factor unitqty stockqty num den leftstock`.split(/\s+/));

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
// Archived records are left out unless asked for
const ARCHIVED = { archived: 'Y for the archived ones instead' };
const current = (column, query) => [`${column} = '${query.archived === 'Y' ? 'N' : 'Y'}'`, true];

// ---- Changing ---------------------------------------------------

// The RPG names that differ from the API's
const FIELDS = { ponumber: 'ref', vendref: 'ref', slip: 'ref', itemtype: 'type', custid: 'custid', goods: 'goods' };

async function change(user, action, body) {
  // Escaped, so the JSON itself is safe in any EBCDIC code page
  const json = JSON.stringify(body).replace(/[\u007f-\uffff]/g,
    (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`);
  if (json.length > 16000) throw new Problem(413, 'That is too long.');
  const [row] = await db.query('CALL KLAPI(?, ?, ?)', [user.id, action, json]);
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
function savable(path, what, action, fields, get, { right, hide = {} }) {
  route('POST', path, `Add ${what}`, { needs: `${right}.add`, hide, body: fields, made: true }, async ({ user, body }) => {
    const { id } = await change(user, action, { ...body, id: 0, changed: NEW });
    return get(id);
  });
  route('PUT', `${path}/:id`, `Change ${what}. Send every field`, { needs: `${right}.change`, hide, body: { ...fields, ...CHANGED } },
    async ({ user, params, body }) => {
      await change(user, action, { ...changedOr(body), id: +params.id });
      return get(+params.id);
    });
}

// Archive and bring back. Kind is what KLARCHS calls it
const ARCHIVES = {};
function archivable(path, what, kind, right, get, hide = {}) {
  ARCHIVES[kind] = path;
  for (const [name, how, about] of [
    ['archive', 'A', `Archive ${what}. It leaves the lists, but still counts in stock and the books`],
    ['restore', 'R', `Bring back ${what} that was archived`],
  ]) {
    route('POST', `${path}/:id/${name}`, about, { needs: `${right}.archive`, hide }, async ({ user, params }) => {
      await change(user, 'arch.set', { id: +params.id, descr: kind, kind: how });
      return get(+params.id);
    });
  }
}

// ---- Signing in -------------------------------------------------

const DEFAULTS = 'NAME, INVDAYS, TAXRATE, TERMS';
// Searches they saved in this company. The main library has them all
const searchesOf = async (user) => (await db.within(db.LIBRARY, () => read(
  'SELECT ID, LISTNAME AS LIST, NAME, QUERY, ATOPEN FROM KLFAV WHERE USERID = ? AND COMPID = ? ORDER BY LISTNAME, UPPER(NAME)', [user.id, user.company.id])))
  .map(({ atopen, ...one }) => ({ ...one, main: atopen === 'Y' }));

const person = async (user) => ({
  id: user.id, username: user.username, name: user.name, roles: user.roles, rights: [...user.rights],
  company: {
    ...(await read(`SELECT ${DEFAULTS}${user.rights.has('money.credit') ? ', CREDITLIM' : ''} FROM KLSET`))[0],
    id: user.company.id, main: user.company.main,
  },
  // A token is for one company only
  ...(user.kind === 'S' && { companies: await auth.companiesOf(user.id), searches: await searchesOf(user) }),
});

route('POST', '/session', 'Sign in on the web page', {
  needs: NOBODY, cookie: 'start', body: { username: text(30, { required: true }), password: text(200, { required: true, raw: true }) },
}, async ({ body }) => ({ secret: await auth.signIn(body.username, body.password) }));

route('POST', '/password', 'Set a web password with a one-time code from an administrator', {
  needs: NOBODY, cookie: 'start',
  body: { username: text(30, { required: true }), code: text(20, { required: true }), password: text(200, { required: true, raw: true }) },
}, async ({ body }) => ({ secret: await auth.setPassword(body.username, body.code, body.password) }));

route('GET', '/session', 'Who you are, and what you may do', { needs: ANYONE }, async ({ user }) => ({ ...await person(user), today: await today() }));

route('PUT', '/session', 'Go to another company', {
  needs: ANYONE, browser: true, body: { company: number(9, 0, { required: true, about: 'Its id, from /session' }) },
}, async ({ user, body }) => {
  await auth.enter(user, body.company);
  return {};
});

route('DELETE', '/session', 'Sign out', { needs: ANYONE, browser: true, cookie: 'end' }, async ({ user }) => {
  await auth.signOut(user);
  return {};
});

route('GET', '/tokens', 'Your tokens for programs', { needs: ANYONE, browser: true }, async ({ user }) => read(
  `SELECT S.ID, S.NAME, COALESCE(NULLIF(C.NAME, ''), CASE C.ISMAIN WHEN 'Y' THEN 'Main company' ELSE C.LIBRARY END) AS COMPANY, CHAR(DATE(S.CREATED), ISO) AS CREATED, CHAR(DATE(S.EXPIRES), ISO) AS EXPIRES
     FROM KLSESS S JOIN KLCOMP C ON C.ID = S.COMPID OR (S.COMPID IS NULL AND C.ISMAIN = 'Y')
    WHERE S.USERID = ? AND S.KIND = 'T' ORDER BY S.ID`, [user.id]));

route('POST', '/tokens', 'Make a token for a program, for one company. It is shown once, and lasts 180 days', {
  needs: 'tokens.make', browser: true, body: { name: text(40, { required: true }), company: number(9, 0, { about: 'Its id, from /session. The one you are in if left out' }) }, made: true,
}, async ({ user, body }) => {
  const company = body.company || user.company.id;
  if (company !== user.company.id) await auth.mustMakeTokens(user, company);
  return { token: await auth.startSession(user.id, 'T', body.name, '180 DAYS', company) };
});

route('DELETE', '/tokens/:id', 'Take back a token', { needs: ANYONE, browser: true }, async ({ user, params }) => {
  const gone = await db.change(
    'DELETE FROM KLSESS WHERE ID = ? AND USERID = ? AND KIND = \'T\'', [+params.id, user.id]);
  if (gone !== 1) throw new Problem(404, 'You have no such token.');
  return {};
});

// Everyone's, for an administrator: in the main company every company's, and
// in another one only those for that company. KLUSERS has the same rule
route('GET', '/tokens/all', 'Everyone\'s tokens that still work', { needs: 'admin', browser: true }, async ({ user }) => read(
  `SELECT S.ID, U.USERNAME, S.NAME, COALESCE(NULLIF(C.NAME, ''), CASE C.ISMAIN WHEN 'Y' THEN 'Main company' ELSE C.LIBRARY END) AS COMPANY,
          CHAR(DATE(S.CREATED), ISO) AS CREATED, CHAR(DATE(S.EXPIRES), ISO) AS EXPIRES
     FROM KLSESS S JOIN KLUSER U ON U.ID = S.USERID
     JOIN KLCOMP C ON C.ID = S.COMPID OR (S.COMPID IS NULL AND C.ISMAIN = 'Y')
    WHERE S.KIND = 'T' AND S.EXPIRES > CURRENT TIMESTAMP ${user.company.main ? '' : `AND C.ID = ${Number(user.company.id)}`}
    ORDER BY U.USERNAME, S.ID`));

route('POST', '/tokens/:id/end', 'Take back anyone\'s token. It stops working at once', { needs: 'admin', browser: true }, async ({ user, params }) => {
  await change(user, 'token.end', { id: +params.id });
  return {};
});

// ---- At a glance ------------------------------------------------

// Each is there only for those who may see what it counts
const SUMMARY = [
  ['ORDERSOPEN', 'orders.see', 'SELECT COUNT(*) FROM KLORDER WHERE STATUS = \'O\''],
  ['ORDERSHELD', 'orders.see', 'SELECT COUNT(*) FROM KLORDER WHERE STATUS = \'H\''],
  ['TOINVOICE', 'shipments.see', 'SELECT COUNT(*) FROM KLSHIP S LEFT JOIN KLINV V ON V.SHIPID = S.ID WHERE V.ID IS NULL'],
  ['OWEDTOUS', 'invoices.see money.credit', 'SELECT COALESCE(SUM(TOTAL - PAID - CREDITED), 0) FROM KLINV'],
  ['OWEDTOUSLATE', 'invoices.see money.credit', 'SELECT COALESCE(SUM(TOTAL - PAID - CREDITED), 0) FROM KLINV WHERE DUEDATE < CURRENT DATE'],
  ['POSOPEN', 'pos.see', 'SELECT COUNT(*) FROM KLPO WHERE STATUS = \'O\''],
  ['TOBILL', 'receipts.see', 'SELECT COUNT(*) FROM KLRCPT R LEFT JOIN KLBILL B ON B.RCPTID = R.ID WHERE B.ID IS NULL'],
  ['WEOWE', 'bills.see money.cost', 'SELECT COALESCE(SUM(TOTAL - PAID), 0) FROM KLBILL'],
  ['WEOWELATE', 'bills.see money.cost', 'SELECT COALESCE(SUM(TOTAL - PAID), 0) FROM KLBILL WHERE DUEDATE < CURRENT DATE'],
  ['LOWSTOCK', 'items.see', 'SELECT COUNT(*) FROM KLITEM I JOIN KLSTOCK K ON K.ITEMID = I.ID WHERE I.ACTIVE = \'Y\' AND K.ONHAND <= I.REORDER'],
  ['STOCKVALUE', 'items.see money.cost', 'SELECT COALESCE(SUM(VALUE), 0) FROM KLSTOCK'],
  ['WORKOPEN', 'work.see', 'SELECT COUNT(*) FROM KLWORK WHERE STATUS IN (\'O\', \'I\')'],
  ['CASH', 'accounts.see money.books', 'SELECT COALESCE(SUM(AMOUNT), 0) FROM KLLINE WHERE ACCTNO = (SELECT ACCTNO FROM KLSETAC WHERE CODE = \'CASH\')'],
];
route('GET', '/summary', 'What needs doing, for the first page. Only what you may see is in it', { needs: ANYONE }, async ({ user }) => {
  const mine = SUMMARY.filter(([, needs]) => mayAll(user, needs));
  if (!mine.length) return {};
  const [row] = await read(`SELECT ${mine.map(([name, , sql]) => `(${sql}) AS ${name}`).join(', ')} FROM SYSIBM.SYSDUMMY1`);
  return Object.fromEntries(Object.entries(row).map(([name, value]) => [name, Number(value)]));
});

// ---- Customers and vendors --------------------------------------

const CONTACT = {
  name: text(40), contact: text(40), phone: text(20), email: text(60),
  address: text(40), city: text(30), region: text(20), postcode: text(12),
};
const CONTACT_COLUMNS = 'ID, NAME, CONTACT, PHONE, EMAIL, ADDRESS, CITY, REGION, POSTCODE';

function partners(path, what, table, own, ownFields, action, hide) {
  const right = path.slice(1);
  const columns = `${CONTACT_COLUMNS}, ${own}, ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED`;
  const get = (id) => readOne(`SELECT ${columns} FROM ${table} WHERE ID = ?`, [id], what);
  route('GET', path, `List ${what}s by name`, { needs: `${right}.see`, hide, query: { ...SEARCH, ...ARCHIVED } }, ({ query }) => {
    const only = where([has('NAME'), like(query.search)], current('ACTIVE', query));
    return read(`SELECT ${columns} FROM ${table} ${only.sql} ORDER BY UPPER(NAME), ID LIMIT ${MOST}`, only.params);
  });
  route('GET', `${path}/:id`, `One ${what}`, { needs: `${right}.see`, hide }, ({ params }) => get(+params.id));
  savable(path, `a ${what}`, action, { ...CONTACT, ...ownFields, active: text(1, YES_NO) }, get, { right, hide });
  archivable(path, `a ${what}`, right, right, get, hide);
}

partners('/customers', 'customer', 'KLCUST', 'CREDITLIM, TAXRATE',
  { creditlim: number(9, 2), taxrate: number(2, 3) }, 'cust.save', HIDE.customer);
partners('/vendors', 'vendor', 'KLVEND', 'TERMS', { terms: number(3, 0, { default: 30 }) }, 'vend.save', {});

// ---- Units of measure -------------------------------------------

// Only those who may see items have any use for them
const UNIT = 'SELECT ID, CODE, NAME, KIND, FACTOR, ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED FROM KLUNIT';
const UNIT_KINDS = 'C=count, W=weight, L=length, A=area, V=volume, T=time, P=pack';
const getUnit = (id) => readOne(`${UNIT} WHERE ID = ?`, [id], 'unit');
route('GET', '/units', 'List units of measure. Those of one kind convert by themselves. What is in a pack is set for each item', {
  needs: 'items.see', query: { search: 'Part of the code or name', kind: UNIT_KINDS, ...ARCHIVED },
}, ({ query }) => {
  const only = where([`(${has('CODE')} OR ${has('NAME')})`, like(query.search)], ['KIND = ?', query.kind], current('ACTIVE', query));
  return read(`${UNIT} ${only.sql} ORDER BY LOCATE(KIND, 'CWLAVTP'), FACTOR, CODE LIMIT ${MOST}`, only.params);
});
route('GET', '/units/:id', 'One unit of measure', { needs: 'items.see' }, ({ params }) => getUnit(+params.id));
savable('/units', 'a unit of measure', 'unit.save', {
  code: text(6, { about: 'Such as DOZ' }), name: text(30), kind: text(1, { of: ['C', 'W', 'L', 'A', 'V', 'T', 'P'], default: 'P', about: UNIT_KINDS }),
  factor: number(7, 10, { about: 'Its size: how many it counts, or how many grams, millimeters, square centimeters, milliliters or minutes it is. 0 for a pack' }), active: text(1, YES_NO),
}, getUnit, { right: 'units' });
archivable('/units', 'a unit of measure', 'units', 'units', getUnit);

// One of a unit is stockqty of the item's own. Num and den are the same
// without rounding: the quantity times num, divided by den
const USABLE = `SELECT N.ITEMID, N.UNIT, N.NAME, DEC(ROUND(DECFLOAT(N.NUM) / N.DEN, 6), 21, 6) AS STOCKQTY, N.NUM, N.DEN, N.HOW, I.UNIT AS STOCKUNIT
  FROM KLITEMUN N JOIN KLITEM I ON I.ID = N.ITEMID`;
const IN_ORDER = "ORDER BY N.ITEMID, LOCATE(N.HOW, 'SOK'), DECFLOAT(N.NUM) / N.DEN, N.UNIT";

async function getItemUnits(id) {
  const { sku, unit } = await readOne('SELECT ID, SKU, UNIT FROM KLITEM WHERE ID = ?', [id], 'item');
  return {
    id, sku, unit,
    lines: await read(`SELECT X.UNIT, U.NAME, X.UNITQTY, X.STOCKQTY FROM KLITUNIT X JOIN KLUNIT U ON U.CODE = X.UNIT
      WHERE X.ITEMID = ? AND X.ACTIVE = 'Y' ORDER BY DECFLOAT(X.STOCKQTY) / X.UNITQTY, X.UNIT`, [id]),
    usable: (await read(`${USABLE} WHERE N.ITEMID = ? ${IN_ORDER}`, [id])).map(({ itemid, stockunit, ...one }) => one),
  };
}
route('GET', '/items/:id/units', 'Every unit an item can be ordered and counted in, and what one of it is in the unit the item is kept in. Lines are the item\'s own conversions',
  { needs: 'items.see' }, ({ params }) => getItemUnits(+params.id));
route('PUT', '/items/:id/units', 'Replace an item\'s own conversions. Orders already saved keep the conversion they had', {
  needs: 'items.change', body: { lines: lines({
    unit: text(6, { about: 'Such as BOX' }), unitqty: number(9, 4, { default: 1, about: 'This many of it, 1 if left out' }), stockqty: number(9, 4, { about: 'is this many of the unit the item is kept in' }),
  }) },
}, async ({ user, params, body }) => {
  await change(user, 'itun.save', { id: +params.id, lines: body.lines.map((l) => ({ code: l.unit, qty: l.unitqty, amount: l.stockqty })) });
  return getItemUnits(+params.id);
});
route('GET', '/units/usable', 'The same units for several items at once', {
  needs: 'items.see', longest: 500, query: { items: 'Up to 40 item ids, with a comma between' },
}, ({ query }) => {
  const ids = (query.items || '').split(',');
  if (ids.length > 40 || !ids.every((id) => /^\d{1,9}$/.test(id))) throw new Problem(422, 'items must be up to 40 item ids, with a comma between.', 'items');
  return read(`${USABLE} WHERE N.ITEMID IN (${ids.map(() => '?').join(', ')}) ${IN_ORDER}`, ids.map(Number));
});
route('GET', '/items/:id/convert', 'What a quantity of an item is in another unit', {
  needs: 'items.see', query: { qty: 'How many', from: 'The unit they are in, the item\'s own if left out', to: 'The unit wanted, the item\'s own if left out' },
}, async ({ params, query }) => {
  const { qty } = check({ qty: number(10, 4, { required: true }) }, { qty: query.qty });
  const { sku, unit, usable } = await getItemUnits(+params.id);
  const [from, to] = ['from', 'to'].map((name) => {
    const code = (query[name] || unit).trim().toUpperCase();
    const one = usable.find((u) => u.unit === code);
    if (!one) throw new Problem(422, `${sku} can't be counted in ${code}. It can be in ${usable.map((u) => u.unit).join(', ')}.`, name);
    return one;
  });
  const [row] = await read('SELECT DEC(ROUND(DECFLOAT(CAST(? AS VARCHAR(40))) * DECFLOAT(CAST(? AS VARCHAR(40))) * DECFLOAT(CAST(? AS VARCHAR(40))) / (DECFLOAT(CAST(? AS VARCHAR(40))) * DECFLOAT(CAST(? AS VARCHAR(40)))), 6), 27, 6) AS STOCKQTY FROM SYSIBM.SYSDUMMY1',
    [qty, from.num, to.den, from.den, to.num].map(String));
  return { id: +params.id, sku, qty, from: from.unit, result: row.stockqty, to: to.unit };
});

// ---- Items, stock and parts -------------------------------------

const ITEM = `SELECT I.ID, I.SKU, I.NAME, I.UNIT, I.SELLUNIT, I.BUYUNIT, I.ITEMTYPE AS TYPE, I.PRICE, I.REORDER, I.ACTIVE,
    COALESCE(K.ONHAND, 0) AS ONHAND, COALESCE(K.VALUE, 0) AS VALUE,
    CASE WHEN K.ONHAND > 0 THEN DEC(ROUND(K.VALUE / K.ONHAND, 4), 13, 4) ELSE 0 END AS COST,
    I.CHANGEDBY, CHAR(I.CHANGED) AS CHANGED
  FROM KLITEM I LEFT JOIN KLSTOCK K ON K.ITEMID = I.ID`;
const getItem = (id) => readOne(`${ITEM} WHERE I.ID = ?`, [id], 'item');

route('GET', '/items', 'List items, with what is in stock', {
  needs: 'items.see', hide: HIDE.item,
  query: { search: 'Part of the item or its name', ...ARCHIVED, low: 'Y for only those to reorder', type: 'B=bought, M=made here' },
}, ({ query }) => {
  const only = where([`(${has('I.SKU')} OR ${has('I.NAME')})`, like(query.search)],
    current('I.ACTIVE', query),
    ['K.ONHAND <= I.REORDER', query.low === 'Y'], ['I.ITEMTYPE = ?', query.type]);
  return read(`${ITEM} ${only.sql} ORDER BY I.SKU LIMIT ${MOST}`, only.params);
});
route('GET', '/items/:id', 'One item', { needs: 'items.see', hide: HIDE.item }, ({ params }) => getItem(+params.id));
savable('/items', 'an item', 'item.save', {
  sku: text(20), name: text(40), unit: text(6, { default: 'EA', about: 'What stock, price and cost are kept in, such as EA. See units' }),
  sellunit: text(6, { about: 'What it is usually sold in, if that differs' }), buyunit: text(6, { about: 'What it is usually bought in, if that differs' }),
  type: text(1, { of: ['B', 'M'], default: 'B', about: 'B=bought, M=made here' }),
  price: number(9, 2), reorder: number(10, 3), active: text(1, YES_NO),
}, getItem, { right: 'items', hide: HIDE.item });
archivable('/items', 'an item', 'items', 'items', getItem, HIDE.item);

const MOVE = `SELECT ID, ITEMID, CHAR(MOVEDATE, ISO) AS DATE, KIND, QTY, VALUE, REF, COALESCE(ENTRYID, 0) AS ENTRYID, ACTIVE, MOVEDBY
  FROM KLMOVE`;
route('GET', '/items/:id/movements', 'What went in and out of stock, newest first',
  { needs: 'items.see', hide: HIDE.item, query: ARCHIVED }, ({ params, query }) => {
    const only = where(['ITEMID = ?', +params.id], current('ACTIVE', query));
    return read(`${MOVE} ${only.sql} ORDER BY ID DESC LIMIT ${MOST}`, only.params);
  });
archivable('/movements', 'a stock movement', 'moves', 'items', (id) => readOne(`${MOVE} WHERE ID = ?`, [id], 'stock movement'), HIDE.item);

route('POST', '/items/:id/stock', 'Receive goods without an order (kind R), or adjust stock up or down (kind A)', {
  needs: 'items.stock', hide: HIDE.item, body: {
    kind: text(1, { of: ['R', 'A'], required: true }), qty: number(10, 3), unit: text(6), unitcost: number(9, 4),
    date: date({ required: true }), ref: text(20),
  },
}, async ({ user, params, body }) => {
  await change(user, 'item.stock', { ...body, id: +params.id });
  return getItem(+params.id);
});

const getParts = (id) => read(
  `SELECT P.ID AS ITEMID, P.SKU, P.NAME, B.QTY, B.UNIT, P.UNIT AS STOCKUNIT, COALESCE(K.ONHAND, 0) AS ONHAND
     FROM KLBOM B JOIN KLITEM P ON P.ID = B.PARTID
     LEFT JOIN KLSTOCK K ON K.ITEMID = P.ID
    WHERE B.ITEMID = ? AND B.ACTIVE = 'Y' ORDER BY P.SKU`, [id]);
route('GET', '/items/:id/parts', 'What one of an item is made of', { needs: 'items.see' }, ({ params }) => getParts(+params.id));
route('PUT', '/items/:id/parts', 'Replace an item\'s parts list', {
  needs: 'items.parts', body: { lines: lines({ sku: text(20), qty: number(7, 4), unit: text(6) }) },
}, async ({ user, params, body }) => {
  await change(user, 'bom.save', { id: +params.id, lines: body.lines.map((l) => ({ code: l.sku, qty: l.qty, unit: l.unit })) });
  return getParts(+params.id);
});

// ---- Sales orders and shipments ---------------------------------

const money = (qty, price) => `DEC(ROUND(${qty} * ${price}, 2), 13, 2)`;

const ORDER = `SELECT O.ID, O.CUSTID, C.NAME AS CUSTNAME, CHAR(O.ORDERDATE, ISO) AS DATE, O.PONUMBER AS REF,
    O.STATUS, O.TAXRATE,
    COALESCE((SELECT SUM(${money('L.QTY', 'L.PRICE')}) FROM KLORDLN L WHERE L.ORDERID = O.ID AND L.ACTIVE = 'Y'), 0) AS TOTAL,
    O.ACTIVE, O.CHANGEDBY, CHAR(O.CHANGED) AS CHANGED
  FROM KLORDER O JOIN KLCUST C ON C.ID = O.CUSTID`;

async function getOrder(id) {
  const order = await readOne(`${ORDER} WHERE O.ID = ?`, [id], 'order');
  order.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, L.QTY, L.UNIT, L.PRICE, L.SHIPPED
       FROM KLORDLN L JOIN KLITEM I ON I.ID = L.ITEMID
      WHERE L.ORDERID = ? AND L.ACTIVE = 'Y' ORDER BY L.LINENO`, [id]);
  return order;
}

const asLines = (list, price) => list.map((l) => ({ code: l.sku, qty: l.qty, unit: l.unit, amount: l[price] }));

route('GET', '/orders', 'List sales orders, newest first', {
  needs: 'orders.see', hide: HIDE.sale,
  query: { search: 'Part of the customer\'s name', status: 'O=open, H=on hold, S=shipped, X=cancelled', ...ARCHIVED },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['O.STATUS = ?', query.status], current('O.ACTIVE', query));
  return read(`${ORDER} ${only.sql} ORDER BY O.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/orders/:id', 'One sales order and its lines', { needs: 'orders.see', hide: HIDE.sale }, ({ params }) => getOrder(+params.id));

const ORDER_BODY = {
  custid: number(9), date: date({ required: true }), ref: text(20),
  lines: lines({ sku: text(20), qty: number(10, 3), unit: text(6), price: number(9, 2) }),
};
const orderBody = (body) => ({
  party: body.custid, date: body.date, ref: body.ref, changed: body.changed, lines: asLines(body.lines, 'price'),
});
route('POST', '/orders', 'Add a sales order. Over the credit limit, it is saved on hold', { needs: 'orders.add', hide: HIDE.sale, body: ORDER_BODY, made: true },
  async ({ user, body }) => getOrder((await change(user, 'order.save', { ...orderBody(body), id: 0, changed: NEW })).id));
route('PUT', '/orders/:id', 'Change a sales order nothing has shipped from', { needs: 'orders.change', hide: HIDE.sale, body: { ...ORDER_BODY, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'order.save', { ...orderBody(changedOr(body)), id: +params.id });
    return getOrder(+params.id);
  });
route('POST', '/orders/:id/cancel', 'Cancel what has not shipped', { needs: 'orders.cancel', hide: HIDE.sale }, async ({ user, params }) => {
  await change(user, 'order.cancel', { id: +params.id });
  return getOrder(+params.id);
});
route('POST', '/orders/:id/release', 'Take an order off credit hold', { needs: 'orders.release', hide: HIDE.sale }, async ({ user, params }) => {
  await change(user, 'order.release', { id: +params.id });
  return getOrder(+params.id);
});

archivable('/orders', 'a sales order', 'orders', 'orders', getOrder, HIDE.sale);

route('GET', '/orders/:id/picking', 'Picking list: what is left to ship of an open order, and how much is in stock. It has no prices',
  { needs: 'orders.see' }, async ({ params }) => {
    const { id, custid, custname, date: day, ref, status } = await getOrder(+params.id);
    if (status !== 'O') throw new Problem(422, 'Only an open order can be picked.');
    return {
      id, custid, custname, date: day, ref,
      lines: await read(
        `SELECT L.ITEMID, I.SKU, I.NAME, L.QTY - L.SHIPPED AS LEFTQTY, L.UNIT, DEC(ROUND(DECFLOAT(L.QTY - L.SHIPPED) * L.NUM / L.DEN, 3), 15, 3) AS LEFTSTOCK, I.UNIT AS STOCKUNIT, COALESCE(K.ONHAND, 0) AS ONHAND
           FROM KLORDLN L JOIN KLITEM I ON I.ID = L.ITEMID LEFT JOIN KLSTOCK K ON K.ITEMID = I.ID
          WHERE L.ORDERID = ? AND L.ACTIVE = 'Y' AND L.QTY > L.SHIPPED ORDER BY L.LINENO`, [id]),
    };
  });

const SHIP = `SELECT S.ID, S.ORDERID, C.ID AS CUSTID, C.NAME AS CUSTNAME, CHAR(S.SHIPDATE, ISO) AS DATE, S.CARRIER,
    S.TRACKING, S.FREIGHT, COALESCE(V.ID, 0) AS INVOICEID, S.ACTIVE, S.SHIPPEDBY
  FROM KLSHIP S JOIN KLORDER O ON O.ID = S.ORDERID
  JOIN KLCUST C ON C.ID = O.CUSTID LEFT JOIN KLINV V ON V.SHIPID = S.ID`;

async function getShipment(id) {
  const ship = await readOne(`${SHIP} WHERE S.ID = ?`, [id], 'shipment');
  ship.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, N.QTY, L.UNIT, L.PRICE
       FROM KLSHIPLN N JOIN KLORDLN L ON L.ORDERID = N.ORDERID AND L.LINENO = N.LINENO
       JOIN KLITEM I ON I.ID = L.ITEMID
      WHERE N.SHIPID = ? ORDER BY N.LINENO`, [id]);
  return ship;
}

route('POST', '/orders/:id/ship', 'Ship some or all of an order. Lines go with the order\'s, in the same order', {
  needs: 'orders.ship', hide: HIDE.sale, made: true, body: {
    date: date({ required: true }), carrier: text(20), tracking: text(30), freight: number(7, 2),
    lines: lines({ qty: number(10, 3) }),
  },
}, async ({ user, params, body }) => getShipment((await change(user, 'ship.post', { ...body, id: +params.id })).id));

route('GET', '/shipments', 'List shipments, newest first', {
  needs: 'shipments.see', hide: HIDE.sale, query: { todo: 'Y for only those to invoice', ...ARCHIVED },
}, ({ query }) => read(`${SHIP} ${where(current('S.ACTIVE', query), ['V.ID IS NULL', query.todo === 'Y']).sql} ORDER BY S.ID DESC LIMIT ${MOST}`));
route('GET', '/shipments/:id', 'One shipment and its lines', { needs: 'shipments.see', hide: HIDE.sale }, ({ params }) => getShipment(+params.id));
archivable('/shipments', 'a shipment', 'shipments', 'shipments', getShipment, HIDE.sale);

// ---- Invoices ---------------------------------------------------

const INVOICE = `SELECT V.ID, V.CUSTID, C.NAME AS CUSTNAME, V.SHIPID, S.ORDERID, CHAR(V.INVDATE, ISO) AS DATE,
    CHAR(V.DUEDATE, ISO) AS DUE, CASE WHEN V.PAID + V.CREDITED < V.TOTAL AND V.DUEDATE < CURRENT DATE THEN 1 ELSE 0 END AS LATE,
    V.GOODS, V.FREIGHT, V.TAX, V.TOTAL, V.PAID, V.CREDITED, V.TOTAL - V.PAID - V.CREDITED AS OWED, V.ACTIVE, COALESCE(V.ENTRYID, 0) AS ENTRYID, V.POSTEDBY
  FROM KLINV V JOIN KLCUST C ON C.ID = V.CUSTID JOIN KLSHIP S ON S.ID = V.SHIPID`;
const PAYMENTS = (table, column) => `SELECT ID, CHAR(PAYDATE, ISO) AS DATE, AMOUNT, REF, ENTRYID, POSTEDBY
  FROM ${table} WHERE ${column} = ? ORDER BY ID`;
const PAY = { date: date({ required: true }), amount: number(9, 2), ref: text(20) };

const CREDIT = `SELECT ID, INVID, KIND, CHAR(CREDDATE, ISO) AS DATE, REASON, GOODS, FREIGHT, TAX, TOTAL, REFUND, RESTOCK,
    COALESCE(ENTRYID, 0) AS ENTRYID, ACTIVE, POSTEDBY
  FROM KLCRED`;

async function getInvoice(id) {
  const invoice = await readOne(`${INVOICE} WHERE V.ID = ?`, [id], 'invoice');
  invoice.lines = (await getShipment(invoice.shipid)).lines;
  invoice.payments = await read(PAYMENTS('KLPAY', 'INVID'), [id]);
  invoice.credits = await read(`${CREDIT} WHERE INVID = ? ORDER BY ID`, [id]);
  return invoice;
}

route('POST', '/shipments/:id/invoice', 'Invoice a shipment. Company settings say how many days later it is due', {
  needs: 'invoices.add', hide: HIDE.sale, made: true, body: { date: date({ required: true }) },
}, async ({ user, params, body }) => getInvoice((await change(user, 'inv.post', { ...body, id: +params.id })).id));

route('GET', '/invoices', 'List invoices, newest first', {
  needs: 'invoices.see', hide: HIDE.sale,
  query: { search: 'Part of the customer\'s name', todo: 'Y for only unpaid ones', ...ARCHIVED },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['V.PAID + V.CREDITED < V.TOTAL', query.todo === 'Y'], current('V.ACTIVE', query));
  return read(`${INVOICE} ${only.sql} ORDER BY V.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/invoices/:id', 'One invoice, its lines, payments and credit notes', { needs: 'invoices.see', hide: HIDE.sale }, ({ params }) => getInvoice(+params.id));
route('POST', '/invoices/:id/payments', 'Take a payment, up to what is owed', { needs: 'invoices.pay', hide: HIDE.sale, body: PAY },
  async ({ user, params, body }) => {
    await change(user, 'inv.pay', { ...body, id: +params.id });
    return getInvoice(+params.id);
  });

route('POST', '/invoices/:id/credit', 'Credit part of an invoice (kind C), or void all of it (kind V). It comes off what is owed first, and the rest is refunded', {
  needs: 'invoices.credit', hide: HIDE.sale, made: true, body: {
    kind: text(1, { of: ['V', 'C'], required: true, about: 'V=void all of it, C=credit part' }), date: date({ required: true }),
    reason: text(40), goods: number(11, 2, { about: 'For kind C: goods to credit. Its tax is worked out' }),
    freight: number(7, 2, { about: 'For kind C: freight to credit' }),
    restock: text(1, { of: ['Y', 'N'], default: 'N', about: 'For kind V: Y if the goods came back into stock' }),
  },
}, async ({ user, params, body }) => {
  await change(user, 'inv.credit', { id: +params.id, kind: body.kind, date: body.date, descr: body.reason,
    amount: body.goods, freight: body.freight, sku: body.restock });
  return getInvoice(+params.id);
});
archivable('/invoices', 'an invoice, with its payments and credit notes', 'invoices', 'invoices', getInvoice, HIDE.sale);

const AGED = (table, partner, column, owed) => `WITH OWED AS (
    SELECT ${column} AS PARTY, ${owed} AS AMOUNT, DAYS(CURRENT DATE) - DAYS(DUEDATE) AS LATE
      FROM ${table} WHERE ${owed} > 0)
  SELECT P.ID, P.NAME,
         SUM(CASE WHEN O.LATE <= 0 THEN O.AMOUNT ELSE 0 END) AS NOTDUE,
         SUM(CASE WHEN O.LATE BETWEEN 1 AND 30 THEN O.AMOUNT ELSE 0 END) AS TO30,
         SUM(CASE WHEN O.LATE BETWEEN 31 AND 60 THEN O.AMOUNT ELSE 0 END) AS TO60,
         SUM(CASE WHEN O.LATE > 60 THEN O.AMOUNT ELSE 0 END) AS OVER60,
         SUM(O.AMOUNT) AS TOTAL
    FROM OWED O JOIN ${partner} P ON P.ID = O.PARTY
   GROUP BY P.ID, P.NAME ORDER BY P.NAME, P.ID`;
route('GET', '/receivables', 'What each customer owes, by days late', { needs: 'invoices.see money.credit' },
  () => read(AGED('KLINV', 'KLCUST', 'CUSTID', 'TOTAL - PAID - CREDITED')));

// ---- Purchase orders, receipts and bills ------------------------

const PO = `SELECT O.ID, O.VENDID, C.NAME AS VENDNAME, CHAR(O.ORDERDATE, ISO) AS DATE, O.VENDREF AS REF, O.STATUS,
    COALESCE((SELECT SUM(${money('L.QTY', 'L.COST')}) FROM KLPOLN L WHERE L.POID = O.ID AND L.ACTIVE = 'Y'), 0) AS TOTAL,
    O.ACTIVE, O.CHANGEDBY, CHAR(O.CHANGED) AS CHANGED
  FROM KLPO O JOIN KLVEND C ON C.ID = O.VENDID`;

async function getPo(id) {
  const po = await readOne(`${PO} WHERE O.ID = ?`, [id], 'purchase order');
  po.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, L.QTY, L.UNIT, L.COST, L.RECEIVED
       FROM KLPOLN L JOIN KLITEM I ON I.ID = L.ITEMID
      WHERE L.POID = ? AND L.ACTIVE = 'Y' ORDER BY L.LINENO`, [id]);
  return po;
}

route('GET', '/purchase-orders', 'List purchase orders, newest first', {
  needs: 'pos.see', hide: HIDE.buy,
  query: { search: 'Part of the vendor\'s name', status: 'O=open, R=received, X=cancelled', ...ARCHIVED },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['O.STATUS = ?', query.status], current('O.ACTIVE', query));
  return read(`${PO} ${only.sql} ORDER BY O.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/purchase-orders/:id', 'One purchase order and its lines', { needs: 'pos.see', hide: HIDE.buy }, ({ params }) => getPo(+params.id));

const PO_BODY = {
  vendid: number(9), date: date({ required: true }), ref: text(20),
  lines: lines({ sku: text(20), qty: number(10, 3), unit: text(6), cost: number(7, 4) }),
};
const poBody = (body) => ({
  party: body.vendid, date: body.date, ref: body.ref, changed: body.changed, lines: asLines(body.lines, 'cost'),
});
route('POST', '/purchase-orders', 'Add a purchase order', { needs: 'pos.add', hide: HIDE.buy, body: PO_BODY, made: true },
  async ({ user, body }) => getPo((await change(user, 'po.save', { ...poBody(body), id: 0, changed: NEW })).id));
route('PUT', '/purchase-orders/:id', 'Change a purchase order nothing has come from', { needs: 'pos.change', hide: HIDE.buy, body: { ...PO_BODY, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'po.save', { ...poBody(changedOr(body)), id: +params.id });
    return getPo(+params.id);
  });
route('POST', '/purchase-orders/:id/cancel', 'Cancel what has not come', { needs: 'pos.cancel', hide: HIDE.buy }, async ({ user, params }) => {
  await change(user, 'po.cancel', { id: +params.id });
  return getPo(+params.id);
});

archivable('/purchase-orders', 'a purchase order', 'pos', 'pos', getPo, HIDE.buy);

const RECEIPT = `SELECT R.ID, R.POID, C.ID AS VENDID, C.NAME AS VENDNAME, CHAR(R.RCPTDATE, ISO) AS DATE, R.SLIP AS REF,
    COALESCE((SELECT SUM(N.COST) FROM KLRCPTLN N WHERE N.RCPTID = R.ID), 0) AS GOODS,
    COALESCE(B.ID, 0) AS BILLID, R.ACTIVE, R.RECEIVEDBY
  FROM KLRCPT R JOIN KLPO O ON O.ID = R.POID
  JOIN KLVEND C ON C.ID = O.VENDID LEFT JOIN KLBILL B ON B.RCPTID = R.ID`;

async function getReceipt(id) {
  const receipt = await readOne(`${RECEIPT} WHERE R.ID = ?`, [id], 'receipt');
  receipt.lines = await read(
    `SELECT L.ITEMID, I.SKU, I.NAME, N.QTY, L.UNIT, L.COST
       FROM KLRCPTLN N JOIN KLPOLN L ON L.POID = N.POID AND L.LINENO = N.LINENO
       JOIN KLITEM I ON I.ID = L.ITEMID
      WHERE N.RCPTID = ? ORDER BY N.LINENO`, [id]);
  return receipt;
}

route('POST', '/purchase-orders/:id/receive', 'Receive some or all of an order. Lines go with the order\'s, in the same order', {
  needs: 'pos.receive', hide: HIDE.buy, made: true, body: { date: date({ required: true }), ref: text(20), lines: lines({ qty: number(10, 3) }) },
}, async ({ user, params, body }) => getReceipt((await change(user, 'rcpt.post', { ...body, id: +params.id })).id));

route('GET', '/receipts', 'List receipts, newest first', {
  needs: 'receipts.see', hide: HIDE.buy, query: { todo: 'Y for only those without a bill', ...ARCHIVED },
}, ({ query }) => read(`${RECEIPT} ${where(current('R.ACTIVE', query), ['B.ID IS NULL', query.todo === 'Y']).sql} ORDER BY R.ID DESC LIMIT ${MOST}`));
route('GET', '/receipts/:id', 'One receipt and its lines', { needs: 'receipts.see', hide: HIDE.buy }, ({ params }) => getReceipt(+params.id));
archivable('/receipts', 'a receipt', 'receipts', 'receipts', getReceipt, HIDE.buy);

const BILL = `SELECT V.ID, V.VENDID, C.NAME AS VENDNAME, V.RCPTID, R.POID, V.VENDREF AS REF,
    CHAR(V.BILLDATE, ISO) AS DATE, CHAR(V.DUEDATE, ISO) AS DUE,
    CASE WHEN V.PAID < V.TOTAL AND V.DUEDATE < CURRENT DATE THEN 1 ELSE 0 END AS LATE,
    V.GOODS, V.FREIGHT, V.TOTAL, V.PAID, V.TOTAL - V.PAID AS OWED, V.ACTIVE, COALESCE(V.ENTRYID, 0) AS ENTRYID, V.POSTEDBY
  FROM KLBILL V JOIN KLVEND C ON C.ID = V.VENDID JOIN KLRCPT R ON R.ID = V.RCPTID`;

async function getBill(id) {
  const bill = await readOne(`${BILL} WHERE V.ID = ?`, [id], 'bill');
  bill.lines = (await getReceipt(bill.rcptid)).lines;
  bill.payments = await read(PAYMENTS('KLVPAY', 'BILLID'), [id]);
  return bill;
}

route('POST', '/receipts/:id/bill', 'Enter the vendor\'s bill for a receipt. Ref is their number', {
  needs: 'bills.add', hide: HIDE.buy, made: true,
  body: { ref: text(20), date: date({ required: true }), goods: number(9, 2), freight: number(7, 2) },
}, async ({ user, params, body }) => getBill((await change(user, 'bill.post', {
  id: +params.id, ref: body.ref, date: body.date, amount: body.goods, freight: body.freight })).id));

route('GET', '/bills', 'List bills, newest first', {
  needs: 'bills.see', hide: HIDE.buy,
  query: { search: 'Part of the vendor\'s name', todo: 'Y for only unpaid ones', ...ARCHIVED },
}, ({ query }) => {
  const only = where([has('C.NAME'), like(query.search)], ['V.PAID < V.TOTAL', query.todo === 'Y'], current('V.ACTIVE', query));
  return read(`${BILL} ${only.sql} ORDER BY V.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/bills/:id', 'One bill, its lines and payments', { needs: 'bills.see', hide: HIDE.buy }, ({ params }) => getBill(+params.id));
route('POST', '/bills/:id/payments', 'Record a payment, up to what is owed', { needs: 'bills.pay', hide: HIDE.buy, body: PAY },
  async ({ user, params, body }) => {
    await change(user, 'bill.pay', { ...body, id: +params.id });
    return getBill(+params.id);
  });
archivable('/bills', 'a bill, with its payments', 'bills', 'bills', getBill, HIDE.buy);
route('GET', '/payables', 'What we owe each vendor, by days late', { needs: 'bills.see money.cost' },
  () => read(AGED('KLBILL', 'KLVEND', 'VENDID', 'TOTAL - PAID')));

// ---- Work orders ------------------------------------------------

const WORK = `SELECT W.ID, W.ITEMID, I.SKU, I.NAME, W.QTY, I.UNIT, CHAR(W.DUEDATE, ISO) AS DATE, W.STATUS, W.DONEQTY, W.COST,
    W.ACTIVE, W.CHANGEDBY, CHAR(W.CHANGED) AS CHANGED
  FROM KLWORK W JOIN KLITEM I ON I.ID = W.ITEMID`;

async function getWork(id) {
  const work = await readOne(`${WORK} WHERE W.ID = ?`, [id], 'work order');
  work.parts = await read(
    `SELECT P.ID AS ITEMID, P.SKU, P.NAME, T.NEED, P.UNIT, COALESCE(K.ONHAND, 0) AS ONHAND
       FROM KLWORKPT T JOIN KLITEM P ON P.ID = T.PARTID
       LEFT JOIN KLSTOCK K ON K.ITEMID = P.ID
      WHERE T.WORKID = ? ORDER BY P.SKU`, [id]);
  return work;
}

route('GET', '/work-orders', 'List work orders, newest first', {
  needs: 'work.see', hide: HIDE.work, query: { todo: 'Y for only unfinished ones', ...ARCHIVED },
}, ({ query }) => read(`${WORK} ${where(current('W.ACTIVE', query), ['W.STATUS IN (\'O\', \'I\')', query.todo === 'Y']).sql} ORDER BY W.ID DESC LIMIT ${MOST}`));
route('GET', '/work-orders/:id', 'One work order and its parts', { needs: 'work.see', hide: HIDE.work }, ({ params }) => getWork(+params.id));
route('POST', '/work-orders', 'Add a work order. Date is when it is due', {
  needs: 'work.add', hide: HIDE.work, made: true, body: { sku: text(20), qty: number(10, 3), unit: text(6), date: date({ required: true }) },
}, async ({ user, body }) => getWork((await change(user, 'work.add', body)).id));
for (const [name, about, fields] of [
  ['issue', 'Take all the parts out of stock, or none if any is short', { date: date({ required: true }) }],
  ['finish', 'Put what was made into stock', { qty: number(10, 3), date: date({ required: true }) }],
  ['cancel', 'Cancel it, before its parts are issued', null],
]) {
  route('POST', `/work-orders/:id/${name}`, about, { needs: `work.${name}`, hide: HIDE.work, body: fields }, async ({ user, params, body }) => {
    await change(user, `work.${name}`, { ...body, id: +params.id });
    return getWork(+params.id);
  });
}

archivable('/work-orders', 'a work order', 'work', 'work', getWork, HIDE.work);

// ---- Accounting -------------------------------------------------

const ACCOUNT = `SELECT ACCTNO, NAME, ACCTTYPE AS TYPE, ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED FROM KLACCT`;
const getAccount = (id) => readOne(`${ACCOUNT} WHERE ACCTNO = ?`, [id], 'account');
const ACCOUNT_BODY = {
  acctno: number(4), name: text(40), type: text(1, { of: ['A', 'L', 'E', 'I', 'X'], required: true, about: 'A=asset, L=liability, E=equity, I=income, X=expense' }), active: text(1, YES_NO),
};

route('GET', '/accounts', 'List accounts', {
  needs: 'accounts.see', query: { search: 'Part of the number or name', ...ARCHIVED },
}, ({ query }) => {
  const only = where([`(${has('NAME')} OR CHAR(ACCTNO) LIKE ? ESCAPE '!')`, like(query.search)], current('ACTIVE', query));
  return read(`${ACCOUNT} ${only.sql} ORDER BY ACCTNO`, only.params);
});
route('GET', '/accounts/:id', 'One account', { needs: 'accounts.see' }, ({ params }) => getAccount(+params.id));
route('POST', '/accounts', 'Add an account', { needs: 'accounts.add', body: ACCOUNT_BODY, made: true }, async ({ user, body }) => {
  await change(user, 'acct.add', { ...body, changed: NEW });
  return getAccount(body.acctno);
});
const { acctno, ...ACCOUNT_CHANGE } = ACCOUNT_BODY;
route('PUT', '/accounts/:id', 'Change an account. Send every field', { needs: 'accounts.change', body: { ...ACCOUNT_CHANGE, ...CHANGED } },
  async ({ user, params, body }) => {
    await change(user, 'acct.save', { ...changedOr(body), acctno: +params.id });
    return getAccount(+params.id);
  });

archivable('/accounts', 'an account', 'accounts', 'accounts', getAccount);

const ENTRY = `SELECT E.ID, CHAR(E.ENTRYDATE, ISO) AS DATE, E.DESCR, E.SOURCE, COALESCE(E.REVERSES, 0) AS REVERSES,
    COALESCE((SELECT MAX(R.ID) FROM KLENTRY R WHERE R.REVERSES = E.ID), 0) AS REVERSEDBY, E.ACTIVE, E.POSTEDBY,
    COALESCE((SELECT SUM(L.AMOUNT) FROM KLLINE L WHERE L.ENTRYID = E.ID AND L.AMOUNT > 0), 0) AS TOTAL
  FROM KLENTRY E`;

async function getEntry(id) {
  const entry = await readOne(`${ENTRY} WHERE E.ID = ?`, [id], 'journal entry');
  entry.lines = await read(
    `SELECT L.ACCTNO, A.NAME, L.AMOUNT FROM KLLINE L JOIN KLACCT A ON A.ACCTNO = L.ACCTNO
      WHERE L.ENTRYID = ? ORDER BY L.LINENO`, [id]);
  return entry;
}

route('GET', '/entries', 'List journal entries, newest first', {
  needs: 'entries.see', hide: HIDE.entry, query: { account: 'Only those on this account', ...ARCHIVED },
}, ({ query }) => {
  const only = where(['E.ID IN (SELECT ENTRYID FROM KLLINE WHERE ACCTNO = ?)',
    query.account && /^\d{1,4}$/.test(query.account) ? +query.account : query.account && 0], current('E.ACTIVE', query));
  return read(`${ENTRY} ${only.sql} ORDER BY E.ID DESC LIMIT ${MOST}`, only.params);
});
route('GET', '/entries/:id', 'One journal entry. Amounts above 0 are debits, below 0 credits', { needs: 'entries.see', hide: HIDE.entry }, ({ params }) => getEntry(+params.id));
route('POST', '/entries', 'Post a journal entry. Each line has a debit or a credit', {
  needs: 'entries.add', hide: HIDE.entry, made: true, body: {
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
  needs: 'entries.reverse', hide: HIDE.entry, made: true, body: { date: date({ required: true }) },
}, async ({ user, params, body }) => getEntry((await change(user, 'entry.reverse', { ...body, id: +params.id })).id));

archivable('/entries', 'a journal entry', 'entries', 'entries', getEntry, HIDE.entry);

route('GET', '/balances', 'Trial balance: each account\'s balance at the end of a day', { needs: 'accounts.see money.books', query: { date: 'The day, today if left out' } },
  async ({ query }) => {
    if (query.date && !isDate(query.date)) throw new Problem(422, 'Type a date as YYYY-MM-DD.', 'date');
    return read(
      `SELECT A.ACCTNO, A.NAME, A.ACCTTYPE AS TYPE, SUM(L.AMOUNT) AS BALANCE
         FROM KLLINE L JOIN KLENTRY E ON E.ID = L.ENTRYID JOIN KLACCT A ON A.ACCTNO = L.ACCTNO
        WHERE E.ENTRYDATE <= ? GROUP BY A.ACCTNO, A.NAME, A.ACCTTYPE HAVING SUM(L.AMOUNT) <> 0 ORDER BY A.ACCTNO`,
      [query.date || await today()]);
  });

// ---- Company settings -------------------------------------------

async function getSettings() {
  const [settings] = await read(`SELECT NAME, ADDRESS, CITY, REGION, POSTCODE, PHONE, EMAIL, TAXNO, INVDAYS, TAXRATE, CREDITLIM, TERMS,
    CHANGEDBY, CHAR(CHANGED) AS CHANGED FROM KLSET`);
  const accounts = await read('SELECT S.CODE, S.NAME, S.ACCTNO, A.NAME AS ACCTNAME FROM KLSETAC S JOIN KLACCT A ON A.ACCTNO = S.ACCTNO ORDER BY S.SEQ');
  return { ...settings, library: db.library(), accounts };
}
route('GET', '/settings', 'Company settings, and the accounts Keel posts to by itself', { needs: 'settings.see' }, getSettings);
route('PUT', '/settings', 'Change company settings. Send every field. Accounts can be left out', {
  needs: 'settings.change', body: {
    name: text(40), address: text(40), city: text(30), region: text(20), postcode: text(12), phone: text(20), email: text(60),
    taxno: text(20, { about: 'Tax number' }), invdays: number(3, 0, { about: 'Days customers have to pay' }),
    taxrate: number(2, 3, { about: 'Sales tax for new customers, in percent' }), creditlim: number(9, 2, { about: 'Credit limit for new customers' }),
    terms: number(3, 0, { about: 'Days to pay, for new vendors' }),
    accounts: lines({ code: text(10, { required: true, about: 'As it was read, such as CASH' }), acctno: number(4) }), ...CHANGED,
  },
}, async ({ user, body }) => {
  const { accounts, ...rest } = changedOr(body);
  await change(user, 'set.save', { ...rest, lines: accounts.map((a) => ({ code: a.code, qty: a.acctno })) });
  return getSettings();
});

// ---- Roles and users --------------------------------------------

route('GET', '/rights', 'Every right a role can have', { needs: 'admin' }, async () => {
  const rights = await read('SELECT CODE, AREA, NAME FROM KLRIGHT WHERE CODE <> \'admin\' ORDER BY SEQ');
  const needs = await read('SELECT CODE, NEEDS FROM KLRTNEED ORDER BY CODE, NEEDS');
  return rights.map((r) => ({ ...r, needs: needs.filter((n) => n.code === r.code).map((n) => n.needs) }));
});

const ROLE = 'SELECT ID, NAME, ABOUT, ISADMIN, ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED FROM KLROLE';
async function getRole(id) {
  const role = await readOne(`${ROLE} WHERE ID = ?`, [id], 'role');
  role.rights = (await read(`SELECT G.CODE FROM KLRIGHT G
    WHERE G.CODE IN (SELECT CODE FROM KLROLERT WHERE ROLEID = ?) ORDER BY G.SEQ`, [id])).map((r) => r.code);
  return role;
}
route('GET', '/roles', 'List roles', { needs: 'admin' }, () => read(`${ROLE} ORDER BY NAME`));
route('GET', '/roles/:id', 'One role, and its rights', { needs: 'admin' }, ({ params }) => getRole(+params.id));
const ROLE_BODY = {
  name: text(30), about: text(60, { about: 'What it is for' }), active: text(1, YES_NO),
  rights: list(text(20, { required: true }), 100, { about: 'Codes from /rights. What a right needs is added' }),
};
const saveRole = async (user, id, { rights, ...body }) =>
  getRole((await change(user, 'role.save', { ...body, id, lines: rights.map((code) => ({ code })) })).id);
route('POST', '/roles', 'Add a role', { needs: 'admin', body: ROLE_BODY, made: true },
  ({ user, body }) => saveRole(user, 0, { ...body, changed: NEW }));
route('PUT', '/roles/:id', 'Change a role. Send every field', { needs: 'admin', body: { ...ROLE_BODY, ...CHANGED } },
  ({ user, params, body }) => saveRole(user, +params.id, changedOr(body)));

const USER = `SELECT U.ID, U.USERNAME, U.NAME, COALESCE(U.IBMIUSER, '') AS IBMIUSER, U.ACTIVE,
    CASE WHEN P.PWHASH <> '' THEN 'Y' ELSE 'N' END AS WEB, U.CHANGEDBY, CHAR(U.CHANGED) AS CHANGED
  FROM KLUSER U LEFT JOIN KLWEBPW P ON P.USERID = U.ID`;
async function withRoles(users) {
  const has = await read('SELECT X.USERID, X.ROLEID, R.NAME FROM KLUSERRL X JOIN KLROLE R ON R.ID = X.ROLEID ORDER BY R.NAME');
  return users.map((u) => {
    const mine = has.filter((x) => x.userid === u.id);
    return { ...u, roles: mine.map((x) => x.roleid), rolenames: mine.map((x) => x.name).join(', ') };
  });
}
const getUser = async (id) => (await withRoles([await readOne(`${USER} WHERE U.ID = ?`, [id], 'user')]))[0];
const USER_BODY = {
  username: text(30), name: text(40), roles: list(number(9, 0, { required: true }), 40, { about: 'Role ids. Their rights add up' }),
  ibmiuser: text(10), active: text(1, YES_NO),
};
const saveUser = async (user, id, { roles, ...body }) =>
  getUser((await change(user, 'user.save', { ...body, id, lines: roles.map((role) => ({ code: String(role) })) })).id);

route('GET', '/users', 'List Keel users', { needs: 'admin' }, async () => withRoles(await read(`${USER} ORDER BY U.USERNAME`)));
route('GET', '/users/:id', 'One Keel user', { needs: 'admin' }, ({ params }) => getUser(+params.id));
route('POST', '/users', 'Add a Keel user', { needs: 'admin', body: USER_BODY, made: true },
  ({ user, body }) => saveUser(user, 0, { ...body, changed: NEW }));
route('PUT', '/users/:id', 'Change a Keel user. Send every field', { needs: 'admin', body: { ...USER_BODY, ...CHANGED } },
  ({ user, params, body }) => saveUser(user, +params.id, changedOr(body)));
route('POST', '/users/:id/code', 'Make a one-time code for setting a web password', { needs: 'admin', made: true },
  async ({ user, params }) => ({ code: (await change(user, 'user.code', { id: +params.id })).message }));

// ---- Lists to search, for the web page --------------------------

const sum = { type: 'number', sum: true };
const flag = (sql) => ({ type: 'text', sql: `CASE WHEN ${sql} THEN 'Y' ELSE 'N' END` });
const words = (names) => Object.fromEntries(names.split(' ').map((name) => [name, 'text']));
const numbers = (names) => Object.fromEntries(names.split(' ').map((name) => [name, 'number']));
const WHO = 'ACTIVE, CHANGEDBY, CHAR(CHANGED) AS CHANGED';
const CONTACT_WORDS = words('name contact phone email address city region postcode active changedby');

const LISTS = {
  customers: { needs: 'customers.see', hide: HIDE.customer, sort: 'name', sql: `SELECT ${CONTACT_COLUMNS}, CREDITLIM, TAXRATE, ${WHO} FROM KLCUST`,
    fields: { id: 'number', ...CONTACT_WORDS, ...numbers('creditlim taxrate') } },
  vendors: { needs: 'vendors.see', sort: 'name', sql: `SELECT ${CONTACT_COLUMNS}, TERMS, ${WHO} FROM KLVEND`,
    fields: { id: 'number', ...CONTACT_WORDS, terms: 'number' } },
  items: { needs: 'items.see', hide: HIDE.item, sort: 'sku',
    sql: `SELECT T.*, CASE WHEN Z.ITEMID IS NULL THEN 'N' ELSE 'Y' END AS STOCKED FROM (${ITEM}) T LEFT JOIN KLSTOCK Z ON Z.ITEMID = T.ID`,
    fields: { id: 'number', ...words('sku name unit sellunit buyunit type active changedby'), ...numbers('price reorder onhand cost'), value: sum,
      what: { type: 'text', sql: "X.SKU CONCAT ' ' CONCAT X.NAME" }, low: { ...flag("X.ACTIVE = 'Y' AND X.STOCKED = 'Y' AND X.ONHAND <= X.REORDER"), show: true } } },
  units: { needs: 'items.see', sort: 'code', sql: UNIT, fields: { id: 'number', ...words('code name kind active changedby'), factor: 'number',
    what: { type: 'text', sql: "X.CODE CONCAT ' ' CONCAT X.NAME" } } },
  movements: { needs: 'items.see', hide: HIDE.item, sort: '-date',
    sql: `SELECT M.ID, M.ITEMID, I.SKU, I.NAME, CHAR(M.MOVEDATE, ISO) AS DATE, M.KIND, M.QTY, I.UNIT, M.VALUE, M.REF, COALESCE(M.ENTRYID, 0) AS ENTRYID, M.ACTIVE, M.MOVEDBY
      FROM KLMOVE M JOIN KLITEM I ON I.ID = M.ITEMID`,
    fields: { ...numbers('id itemid entryid'), ...words('sku name unit kind ref active movedby'), date: 'date', qty: sum, value: sum, what: { type: 'text', sql: "X.SKU CONCAT ' ' CONCAT X.NAME" } } },
  orders: { needs: 'orders.see', hide: HIDE.sale, sort: '-id', sql: ORDER,
    fields: { ...numbers('id custid'), ...words('custname ref status active changedby'), date: 'date', total: sum } },
  shipments: { needs: 'shipments.see', hide: HIDE.sale, sort: '-id', sql: SHIP,
    fields: { ...numbers('id orderid custid invoiceid'), ...words('custname carrier tracking active shippedby'), date: 'date', freight: sum, invoiced: flag('X.INVOICEID > 0') } },
  invoices: { needs: 'invoices.see', hide: HIDE.sale, sort: '-id', sql: INVOICE,
    fields: { ...numbers('id custid shipid orderid entryid late'), ...words('custname active postedby'), date: 'date', due: 'date', goods: sum, freight: sum, tax: sum, total: sum, paid: sum, credited: sum, owed: sum,
      unpaid: flag('X.OWED > 0') } },
  'purchase-orders': { needs: 'pos.see', hide: HIDE.buy, sort: '-id', sql: PO,
    fields: { ...numbers('id vendid'), ...words('vendname ref status active changedby'), date: 'date', total: sum } },
  receipts: { needs: 'receipts.see', hide: HIDE.buy, sort: '-id', sql: RECEIPT,
    fields: { ...numbers('id poid vendid billid'), ...words('vendname ref active receivedby'), date: 'date', goods: sum, billed: flag('X.BILLID > 0') } },
  bills: { needs: 'bills.see', hide: HIDE.buy, sort: '-id', sql: BILL,
    fields: { ...numbers('id vendid rcptid poid entryid late'), ...words('vendname ref active postedby'), date: 'date', due: 'date', goods: sum, freight: sum, total: sum, paid: sum, owed: sum, unpaid: flag('X.OWED > 0') } },
  'work-orders': { needs: 'work.see', hide: HIDE.work, sort: '-id', sql: WORK,
    fields: { ...numbers('id itemid'), ...words('sku name unit status active changedby'), date: 'date', qty: sum, doneqty: sum, cost: sum,
      what: { type: 'text', sql: "X.SKU CONCAT ' ' CONCAT X.NAME" }, late: flag("X.STATUS IN ('O', 'I') AND X.DATE < CHAR(CURRENT DATE, ISO)") } },
  accounts: { needs: 'accounts.see', key: 'acctno', sort: 'acctno', sql: ACCOUNT,
    fields: { acctno: 'number', ...words('name type active changedby'), what: { type: 'text', sql: "CHAR(X.ACCTNO) CONCAT ' ' CONCAT X.NAME" } } },
  entries: { needs: 'entries.see', hide: HIDE.entry, sort: '-id', sql: ENTRY,
    fields: { ...numbers('id reverses reversedby'), ...words('descr source active postedby'), date: 'date', total: sum,
      reversed: { type: 'text', sql: "CASE WHEN X.REVERSEDBY > 0 THEN 'Y' WHEN X.REVERSES > 0 THEN 'R' ELSE 'N' END" },
      account: { type: 'number', match: (n) => `X.ID IN (SELECT Z.ENTRYID FROM KLLINE Z WHERE Z.ACCTNO = ${n})` } } },
  users: { needs: 'admin', sort: 'username', archived: false,
    sql: `SELECT U.ID, U.USERNAME, U.NAME, COALESCE(U.IBMIUSER, '') AS IBMIUSER, U.ACTIVE, CASE WHEN P.PWHASH <> '' THEN 'Y' ELSE 'N' END AS WEB,
        COALESCE((SELECT LISTAGG(R.NAME, ', ') WITHIN GROUP (ORDER BY R.NAME) FROM KLUSERRL Z JOIN KLROLE R ON R.ID = Z.ROLEID WHERE Z.USERID = U.ID), '') AS ROLENAMES
      FROM KLUSER U LEFT JOIN KLWEBPW P ON P.USERID = U.ID`,
    fields: { id: 'number', ...words('username name ibmiuser active web rolenames') } },
  roles: { needs: 'admin', sort: 'name', archived: false, sql: ROLE, fields: { id: 'number', ...words('name about isadmin active') } },
};
for (const [name, { needs, hide = {}, ...one }] of Object.entries(LISTS)) {
  route('GET', `/lists/${name}`, `Search, sort and group ${name.replace('-', ' ')}, a page at a time`, { needs, hide, query: QUERY, longest: 4000 },
    ({ query, gone }) => listing(read, one, query, gone));
}

// Like signing in, this is only about the web page, so RPG has no part in it
route('POST', '/searches', 'Save a search of a list, for yourself in this company. One with the same name is replaced', {
  needs: ANYONE, browser: true, made: true, body: {
    list: text(20, { required: true, of: Object.keys(LISTS) }), name: text(40, { required: true }), query: text(2000, { about: 'As in the address of the web page' }),
    main: text(1, { of: ['Y', 'N'], default: 'N', about: 'Y to use it when the list opens' }),
  },
}, async ({ user, body }) => {
  await db.within(db.LIBRARY, async () => {
    const which = [user.id, user.company.id, body.list];
    const mine = await read('SELECT NAME FROM KLFAV WHERE USERID = ? AND COMPID = ? AND LISTNAME = ?', which);
    if (mine.length >= 50 && !mine.some((one) => one.name === body.name)) throw new Problem(422, 'You have 50 already. Remove one first.', 'name');
    if (body.main === 'Y') await db.change("UPDATE KLFAV SET ATOPEN = 'N' WHERE USERID = ? AND COMPID = ? AND LISTNAME = ?", which);
    await db.change('DELETE FROM KLFAV WHERE USERID = ? AND COMPID = ? AND LISTNAME = ? AND NAME = ?', [...which, body.name]);
    await db.change('INSERT INTO KLFAV (USERID, COMPID, LISTNAME, NAME, QUERY, ATOPEN) VALUES (?, ?, ?, ?, ?, ?)', [...which, body.name, body.query, body.main]);
  });
  return searchesOf(user);
});
route('DELETE', '/searches/:id', 'Remove a search you saved', { needs: ANYONE, browser: true }, async ({ user, params }) => {
  await db.within(db.LIBRARY, () => db.change('DELETE FROM KLFAV WHERE ID = ? AND USERID = ? AND COMPID = ?', [+params.id, user.id, user.company.id]));
  return searchesOf(user);
});

// ---- Notes, and what was changed --------------------------------

// Whoever may see a record may read its notes. A change to an amount they
// may not see is left out. Kind is what KLNOTES calls it
const NOTED = {
  customers: ['/customers', 'a customer'], vendors: ['/vendors', 'a vendor'], items: ['/items', 'an item'], orders: ['/orders', 'a sales order'],
  shipments: ['/shipments', 'a shipment'], invoices: ['/invoices', 'an invoice'], pos: ['/purchase-orders', 'a purchase order'],
  receipts: ['/receipts', 'a receipt'], bills: ['/bills', 'a bill'], work: ['/work-orders', 'a work order'], accounts: ['/accounts', 'an account'], entries: ['/entries', 'a journal entry'],
};
const NOTES_MOST = 200;
// They are kept in UTC, and given as a time everywhere understands
const asUtc = (row) => ({ ...row, at: row.at.replace(/^(\d{4}-\d{2}-\d{2}).(\d{2}).(\d{2}).(\d{2}).*$/, '$1T$2:$3:$4Z') });

async function feed(user, kind, id, query = {}) {
  await readOne(`SELECT RECID FROM KLTITLE WHERE RECID = ? AND KIND = '${kind}'`, [id], 'record');
  const rows = await read(
    `SELECT F.TYPE, F.ID, F.WHOBY AS USERNAME, F.NAME, CHAR(F.WROTE) AS AT, F.BODY, F.TELLS, F.SAYS, F.LABEL, F.ABOUT, F.WAS, F.NOW
       FROM KLFEED F
      WHERE F.RECID = ? AND F.KIND = '${kind}' ${query.changes === 'N' ? "AND F.TYPE = 'N'" : ''}
        AND (F.NEEDS = '' OR EXISTS (SELECT 1 FROM KLMAY M WHERE M.USERID = ? AND M.CODE = F.NEEDS))
      ORDER BY F.WROTE DESC, F.TYPE, F.ID DESC LIMIT ${NOTES_MOST + 1}`, [id, user.id]);
  return {
    rows: rows.slice(0, NOTES_MOST).map(asUtc).map((r) => ({
      type: r.type === 'N' ? 'note' : 'change', id: Number(r.id), at: r.at, username: r.username, name: r.name,
      ...(r.type === 'N' ? { text: r.body, told: r.tells, mine: r.username === user.username }
        : { text: r.says, label: r.label, about: r.about, was: r.was, now: r.now }),
    })),
    more: rows.length > NOTES_MOST,
  };
}

for (const [kind, [path, what]] of Object.entries(NOTED)) {
  route('GET', `${path}/:id/notes`, `Notes on ${what}, and what was changed on it, newest first`, { needs: `${kind}.see`, query: { changes: 'N for only the notes' } },
    ({ user, params, query }) => feed(user, kind, +params.id, query));
  route('POST', `${path}/:id/notes`, `Write a note on ${what}. Those it names are told in Keel only: no mail is sent`, {
    needs: `${kind}.see notes.write`, made: true,
    body: { text: text(2000, { required: 'Type the note first.', long: true }), tell: list(text(30), 20, { about: 'User names of those to tell, from /people. They must be able to see the record' }) },
  }, async ({ user, params, body }) => {
    await change(user, 'note.add', { id: +params.id, descr: kind, text: body.text, lines: body.tell.map((name) => ({ code: name })) });
    return feed(user, kind, +params.id);
  });
}
route('DELETE', '/notes/:id', 'Remove a note you wrote. An administrator can remove anyone\'s', { needs: 'notes.write' }, async ({ user, params }) => {
  await change(user, 'note.remove', { id: +params.id });
  return {};
});

route('GET', '/people', 'Who can be told about a kind of record', {
  needs: 'notes.write', query: { about: `Such as orders: ${Object.keys(NOTED).join(', ')}` },
}, ({ user, query }) => {
  if (!Object.hasOwn(NOTED, query.about || '')) throw new Problem(422, `about must be one of ${Object.keys(NOTED).join(', ')}.`, 'about');
  if (!user.rights.has(`${query.about}.see`)) throw new Problem(403, 'Your roles don\'t let you see those.');
  return read(`SELECT U.USERNAME, U.NAME FROM KLUSER U JOIN KLMAY M ON M.USERID = U.ID AND M.CODE = ? WHERE U.ACTIVE = 'Y' ORDER BY UPPER(U.NAME), U.ID LIMIT ${MOST}`, [`${query.about}.see`]);
});

const unread = async (user) => Number((await db.query("SELECT COUNT(*) AS N FROM KLINBOX WHERE USERID = ? AND SEEN = 'N'", [user.id]))[0].n);
route('GET', '/inbox', 'Notes you were told about, newest first, and how many are new', { needs: ANYONE, query: { all: 'Y for those you have seen too' } }, async ({ user, query }) => ({
  count: await unread(user),
  rows: (await read(
    `SELECT I.ID, I.KIND, I.RECID, I.NAME, CHAR(I.WROTE) AS AT, I.BODY AS TEXT, I.SEEN,
            COALESCE((SELECT T.TITLE FROM KLTITLE T WHERE T.KIND = I.KIND AND T.RECID = I.RECID), '') AS TITLE
       FROM KLINBOX I WHERE I.USERID = ? ${query.all === 'Y' ? '' : "AND I.SEEN = 'N'"} ORDER BY I.ID DESC LIMIT 100`, [user.id]))
    .map(asUtc).map((r) => ({ ...r, id: Number(r.id), recid: Number(r.recid), path: NOTED[r.kind][0] })),
}));
// For the bell. In a browser it also says which other companies have some
route('GET', '/inbox/count', 'How many notes you were told about and have not seen', { needs: ANYONE }, async ({ user }) => {
  const count = await unread(user);
  if (user.kind !== 'S') return { count };
  const others = [];
  for (const one of await auth.companiesOf(user.id, true)) {
    if (one.id === user.company.id) continue;
    const there = await db.within(one.library, () => unread(user));
    if (there) others.push({ id: one.id, name: one.name, count: there });
  }
  return { count, others };
});
route('POST', '/inbox/seen', 'Mark one of them as seen, or all of them', { needs: ANYONE, body: { id: number(9, 0, { about: 'The note. All of them if left out' }) } }, async ({ user, body }) => {
  await change(user, 'note.seen', { id: body.id });
  return { count: await unread(user) };
});

// ---- What there is, as OpenAPI ----------------------------------

// What the fields mean, where the name alone doesn't say
const ABOUT = {
  creditlim: 'Credit limit. 0 means no credit', taxrate: 'Sales tax, in percent', terms: 'Days we have to pay a bill',
  region: 'State or region', active: 'Y or N', unit: 'The unit qty is in, such as BOX: any the item converts to. The item\'s own if left out', reorder: 'Low when stock is at or under this',
  custid: 'Customer id', vendid: 'Vendor id', sku: 'Item code, such as LAMP-DESK', ref: 'Their number, or another reference',
  changed: 'As it was read', acctno: 'Account number, 1000 to 9999', descr: 'What it is for',
  goods: 'What the bill charges for goods, without freight', price: 'Price of one, in the unit of the line or item', cost: 'Cost of one, in the unit of the line or item',
  unitcost: 'Cost of one, in the unit given, when adding. The average if left out',
  kind: 'R=received without an order, A=adjusted. A quantity below 0 takes away',
};
const describeField = (name, f) => f.about || ABOUT[name];

const TYPES = {
  text: (f) => ({ type: 'string', maxLength: f.max, ...(f.of && { enum: f.of }) }),
  number: () => ({ type: 'number' }),
  date: () => ({ type: 'string', format: 'date' }),
  list: (f) => ({ type: 'array', maxItems: f.most, items: TYPES[f.of.kind](f.of) }),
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
      ...(r.needs && r.needs !== NOBODY && { description: `Rights it takes: ${r.needs.replace(' ', ', ')}` }),
      parameters: [
        ...(path.includes('{id}') ? [{ name: 'id', in: 'path', required: true, schema: { type: 'integer' } }] : []),
        ...Object.entries(r.query).map(([name, about]) => ({ name, in: 'query', description: about, schema: { type: 'string' } })),
      ],
      ...(r.body && { requestBody: { required: true, content: { 'application/json': { schema: schema(r.body) } } } }),
      responses: {
        [r.made ? 201 : 200]: { description: 'Done' },
        ...(r.body && { 422: { description: 'What is wrong, as {message, field}' } }),
      },
      ...(r.needs === NOBODY && { security: [] }),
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

const mayAll = (user, needs) => !needs || needs.split(' ').every((right) => user.rights.has(right));

function mustBeAllowed(route, user) {
  if (route.needs === NOBODY) return;
  if (!user) throw new Problem(401, 'Sign in first.');
  if (route.browser && user.kind !== 'S') throw new Problem(403, 'Do this on the web page, not with a token.');
  const lacks = route.needs.split(' ').find((right) => right && !user.rights.has(right));
  if (lacks) {
    const name = user.names.get(lacks) || lacks;
    throw new Problem(403, `Your roles don't let you ${name[0].toLowerCase()}${name.slice(1)}.`);
  }
}

// The amounts someone may not see are taken out of all they get
function withoutHidden(value, gone) {
  if (Array.isArray(value)) return value.map((one) => withoutHidden(one, gone));
  if (value === null || typeof value !== 'object') return value;
  return Object.fromEntries(Object.entries(value).filter(([name]) => !gone.has(name)).map(([name, v]) => [name, withoutHidden(v, gone)]));
}

// and may not be sent either, so that nobody changes what they can't see
function refuseHidden(body, gone) {
  for (const [name, value] of Object.entries(body)) {
    if (gone.has(name) && value !== undefined && value !== null && value !== '') {
      throw new Problem(403, `Your roles don't let you see or set ${name}. Leave it out.`, name);
    }
    if (Array.isArray(value)) for (const line of value) if (line && typeof line === 'object') refuseHidden(line, gone);
  }
}

// Every call comes through here, from the REST API and from MCP. All it
// reads and changes is in the library of the company the user is in
const perform = (route, user, ...rest) =>
  (user ? db.within(user.company.library, () => performHere(route, user, ...rest)) : performHere(route, user, ...rest));

async function performHere(route, user, path, query, body) {
  mustBeAllowed(route, user);
  for (const name of Object.keys(query)) {
    if (!Object.hasOwn(route.query, name)) throw new Problem(422, `There is no option called ${name.slice(0, 40)}.`);
    if (query[name].length > (route.longest || 40)) throw new Problem(422, 'Search for something shorter.', name);
  }
  const gone = new Set(Object.keys(route.hide).filter((name) => !user.rights.has(route.hide[name])));
  const clean = check(route.body || {}, body);
  if (gone.size) refuseHidden(body, gone);
  const out = await route.run({ user, gone, query, params: route.pattern.exec(path).groups || {}, body: clean });
  return gone.size ? withoutHidden(out, gone) : out;
}

module.exports = { routes, LISTS, ARCHIVES, describe, schema, mustBeAllowed, perform };
