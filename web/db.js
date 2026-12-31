'use strict';
// Db2 on this IBM i, as the user running this program. One connection is
// used, one statement at a time, to stay light on a shared system.

const { dbconn, dbstmt } = require('idb-connector');

let conn = null;
let last = Promise.resolve();

function connection() {
  if (!conn) {
    conn = new dbconn();
    conn.conn('*LOCAL');
  }
  return conn;
}

function reset() {
  try { conn.disconn(); conn.close(); } catch { /* it was already broken */ }
  conn = null;
}

function step(call) {
  return new Promise((resolve, reject) =>
    call((out, error) => (error ? reject(error) : resolve(out))));
}

async function run(sql, params, wantsRows) {
  const stmt = new dbstmt(connection());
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
  const mine = last.then(async () => {
    try {
      return await run(sql, params, wantsRows);
    } catch (error) {
      // 08 is a lost connection. The next statement gets a new one
      if (/SQLSTATE=(08|HY)/.test(error.message)) reset();
      throw error;
    }
  });
  last = mine.catch(() => {});
  return mine;
}

module.exports = {
  // Rows, with names in lower case and every value a string or null
  query: (sql, params = []) => queued(sql, params, true),
  // How many rows were changed
  change: (sql, params = []) => queued(sql, params, false),
};
