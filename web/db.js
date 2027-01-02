'use strict';
// Db2 on this IBM i, as the user running this program. Whose data a statement
// or a program uses is up to the library list, so each company has a
// connection of its own, with its library first in the list. A connection
// does one statement at a time, to stay light on a shared system.

const { AsyncLocalStorage } = require('node:async_hooks');
const { dbconn, dbstmt, SQL_ATTR_DBC_SYS_NAMING, SQL_TRUE } = require('idb-connector');

function nameOf(library) {
  const name = String(library).trim().toUpperCase();
  if (!/^[A-Z$#@][A-Z0-9$#@_]{0,9}$/.test(name)) throw new Error('That isn\'t the name of a library. Check KEEL_LIB.');
  return name;
}
// Where the programs and the list of companies are. A company can be there too
const LIBRARY = nameOf(process.env.KEEL_LIB || 'KEEL');

// Which company's library this request works in. Outside of within there is no
// company, only the list of them
const working = new AsyncLocalStorage();
const library = () => working.getStore() || LIBRARY;
const within = (name, run) => working.run(nameOf(name), run);

const links = new Map();
function link() {
  const name = library();
  if (!links.has(name)) links.set(name, { name, conn: null, last: Promise.resolve() });
  return links.get(name);
}

async function connection(to) {
  if (!to.conn) {
    to.conn = new dbconn();
    try {
      to.conn.conn('*LOCAL');
      // Names without a library are looked for in the library list
      to.conn.setConnAttr(SQL_ATTR_DBC_SYS_NAMING, SQL_TRUE);
      const ours = [...new Set([to.name, LIBRARY])];
      await runOn(to.conn, `CALL QSYS2.QCMDEXC('CHGLIBL LIBL(${ours.join(' ')} QGPL QTEMP) CURLIB(${to.name})')`, [], false);
      // Procedures are looked for in the path instead, which stays as it was
      await runOn(to.conn, `SET PATH = SYSTEM PATH, ${ours.join(', ')}`, [], false);
    } catch (error) {
      reset(to);
      throw error;
    }
  }
  return to.conn;
}

function reset(to) {
  try { to.conn.disconn(); to.conn.close(); } catch { /* it was already broken */ }
  to.conn = null;
}

function step(call) {
  return new Promise((resolve, reject) =>
    call((out, error) => (error ? reject(error) : resolve(out))));
}

async function runOn(where, sql, params, wantsRows) {
  const stmt = new dbstmt(where);
  try {
    await new Promise((ok, no) => stmt.prepare(sql, (e) => (e ? no(e) : ok())));
    if (params.length) {
      await new Promise((ok, no) => stmt.bindParameters(params, (e) => (e ? no(e) : ok())));
    }
    await step((done) => stmt.execute(done));
    if (!wantsRows) return stmt.numRows();
    const rows = await step((done) => stmt.fetchAll(done));
    return (rows || []).map((row) => Object.fromEntries(
      Object.entries(row).map(([name, value]) => [name.toLowerCase(), value])));
  } finally {
    stmt.close();
  }
}

function queued(sql, params, wantsRows) {
  // Chosen now, not when its turn comes
  const to = link();
  const mine = to.last.then(async () => {
    try {
      return await runOn(await connection(to), sql, params, wantsRows);
    } catch (error) {
      // 08 is a lost connection. The next statement gets a new one
      if (/SQLSTATE=(08|HY)/.test(error.message)) reset(to);
      throw error;
    }
  });
  to.last = mine.catch(() => {});
  return mine;
}

module.exports = {
  LIBRARY, library, within,
  // Rows, with names in lower case and every value a string or null
  query: (sql, params = []) => queued(sql, params, true),
  // How many rows were changed
  change: (sql, params = []) => queued(sql, params, false),
};
