'use strict';
// Who is using the web page or API. Browsers have a cookie, programs a
// token. Only hashes of these, and of passwords, are kept.

const crypto = require('node:crypto');
const { promisify } = require('node:util');
const db = require('./db');
const { Problem } = require('./problem');

const scrypt = promisify(crypto.scrypt);
const COST = { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };
const SESSION_HOURS = 12;
const MAX_FAILS = 5;
const LOCK_MINUTES = 15;
const MIN_PASSWORD = 10;

const LOCKED = `Too many tries. Wait ${LOCK_MINUTES} minutes, or ask an administrator for a code.`;

const sha256 = (text) => crypto.createHash('sha256').update(text, 'utf8').digest('hex');

async function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const key = await scrypt(password.normalize('NFKC'), salt, 32, COST);
  return ['scrypt', COST.N, COST.r, COST.p, salt.toString('hex'), key.toString('hex')].join(':');
}

async function passwordMatches(password, stored) {
  const [kind, N, r, p, salt, key] = stored.split(':');
  if (kind !== 'scrypt') return false;
  const made = await scrypt(password.normalize('NFKC'), Buffer.from(salt, 'hex'), 32,
    { N: +N, r: +r, p: +p, maxmem: COST.maxmem });
  return crypto.timingSafeEqual(made, Buffer.from(key, 'hex'));
}

// So that an unknown user takes as long as a wrong password
const decoy = hashPassword(crypto.randomBytes(16).toString('hex'));

function sameText(a, b) {
  return crypto.timingSafeEqual(Buffer.from(sha256(a)), Buffer.from(sha256(b)));
}

async function findUser(username) {
  const [row] = await db.query(
    `SELECT U.ID, U.USERNAME, U.NAME, P.PWHASH, P.CODEHASH,
            CASE WHEN P.CODEUNTIL > CURRENT TIMESTAMP THEN 'Y' ELSE 'N' END AS CODEOK,
            CASE WHEN P.LOCKUNTIL > CURRENT TIMESTAMP THEN 'Y' ELSE 'N' END AS LOCKED
       FROM KLUSER U JOIN KLWEBPW P ON P.USERID = U.ID
      WHERE U.USERNAME = ? AND U.ACTIVE = 'Y'`, [username.trim().toLowerCase()]);
  return row && { ...row, id: Number(row.id) };
}

// Counted before the check, so that trying many at once doesn't help
async function countTry(userId) {
  const counted = await db.change(
    `UPDATE KLWEBPW
        SET FAILS = CASE WHEN LOCKUNTIL IS NOT NULL THEN 1 ELSE FAILS + 1 END,
            LOCKUNTIL = CASE WHEN LOCKUNTIL IS NULL AND FAILS + 1 >= ${MAX_FAILS}
                             THEN CURRENT TIMESTAMP + ${LOCK_MINUTES} MINUTES END
      WHERE USERID = ? AND (LOCKUNTIL IS NULL OR LOCKUNTIL <= CURRENT TIMESTAMP)`, [userId]);
  if (counted !== 1) throw new Problem(429, LOCKED);
}

// The companies someone may go into, the main one first
// The page has no use for the libraries, so they are only there if asked for
const companiesOf = async (userId, libraries) => (await db.query(
  `SELECT C.ID, C.LIBRARY, COALESCE(NULLIF(C.NAME, ''), CASE C.ISMAIN WHEN 'Y' THEN 'Main company' ELSE C.LIBRARY END) AS NAME FROM KLCOMP C
    WHERE C.ACTIVE = 'Y' AND C.ID IN (SELECT E.COMPID FROM KLENTER E WHERE E.USERID = ?)
    ORDER BY C.ISMAIN DESC, UPPER(C.NAME), C.ID`, [userId])).map((c) => ({ id: +c.id, name: c.name.trim(), ...(libraries && { library: c.library.trim() }) }));

// Without a company it is for the first one they may go into
async function startSession(userId, kind, name, expires, companyId) {
  const company = companyId || (await companiesOf(userId))[0]?.id || null;
  const secret = (kind === 'T' ? 'keel_' : '') + crypto.randomBytes(32).toString('hex');
  await db.change(
    `INSERT INTO KLSESS (HASH, USERID, KIND, NAME, COMPID, EXPIRES)
     VALUES (?, ?, ?, ?, ${company ? Number(company) : 'NULL'}, CURRENT TIMESTAMP + ${expires})`, [sha256(secret), userId, kind, name]);
  return secret;
}

async function signIn(username, password) {
  await db.change('DELETE FROM KLSESS WHERE EXPIRES < CURRENT TIMESTAMP');
  const user = await findUser(username);
  if (user && user.locked === 'Y') throw new Problem(429, LOCKED);
  if (user) await countTry(user.id);
  const good = await passwordMatches(password, (user && user.pwhash) || await decoy);
  if (!user || !user.pwhash || !good) {
    throw new Problem(401, 'That user name and password don\'t go together.', 'password');
  }
  await db.change('UPDATE KLWEBPW SET FAILS = 0, LOCKUNTIL = NULL WHERE USERID = ?', [user.id]);
  return startSession(user.id, 'S', '', `${SESSION_HOURS} HOURS`);
}

// Set a password with the one-time code an administrator gave out. It
// also signs the user out everywhere else
async function setPassword(username, code, password) {
  if ([...password].length < MIN_PASSWORD) {
    throw new Problem(422, `Use at least ${MIN_PASSWORD} characters.`, 'password');
  }
  const user = await findUser(username);
  if (user && user.locked === 'Y') throw new Problem(429, LOCKED);
  if (user) await countTry(user.id);
  const typed = code.toUpperCase().replace(/[^0-9A-Z]/g, '');
  const right = user && user.codeok === 'Y' && user.codehash.trim() !== ''
    && sameText(sha256(typed), user.codehash.trim().toLowerCase());
  if (!right) {
    throw new Problem(401, 'That code doesn\'t work for this user. Codes last a day and work once.', 'code');
  }
  const used = await db.change(
    `UPDATE KLWEBPW
        SET PWHASH = ?, CODEHASH = '', CODEUNTIL = NULL, FAILS = 0, LOCKUNTIL = NULL
      WHERE USERID = ? AND CODEHASH = ?`, [await hashPassword(password), user.id, user.codehash]);
  if (used !== 1) throw new Problem(401, 'That code was just used.', 'code');
  await db.change('DELETE FROM KLSESS WHERE USERID = ?', [user.id]);
  return startSession(user.id, 'S', '', `${SESSION_HOURS} HOURS`);
}

async function whoIs(secret) {
  if (!secret || secret.length > 100) return null;
  const [row] = await db.query(
    `SELECT U.ID, U.USERNAME, U.NAME, S.KIND, S.ID AS SESSION, C.ID AS COMPID, C.LIBRARY, C.ISMAIN
       FROM KLSESS S JOIN KLUSER U ON U.ID = S.USERID
       JOIN KLCOMP C ON C.ACTIVE = 'Y' AND (C.ID = S.COMPID OR (S.COMPID IS NULL AND C.ISMAIN = 'Y'))
      WHERE S.HASH = ? AND S.EXPIRES > CURRENT TIMESTAMP AND U.ACTIVE = 'Y'`, [sha256(secret)]);
  if (!row) return null;
  const { compid, library, ismain, ...user } = row;
  const company = { id: +compid, library: library.trim(), main: ismain === 'Y' };
  return db.within(company.library, () => withRights({ ...user, id: +user.id, session: +user.session, company }));
}

// What they may do in the company they are in. Asked each time, so a change
// of roles works at once
async function withRights(user) {
  const all = await db.query(
    `SELECT G.CODE, G.NAME, CASE WHEN M.CODE IS NULL THEN 'N' ELSE 'Y' END AS MAY
       FROM KLRIGHT G LEFT JOIN KLMAY M ON M.CODE = G.CODE AND M.USERID = ? ORDER BY G.SEQ`, [user.id]);
  const roles = await db.query(
    `SELECT R.NAME, R.ISADMIN FROM KLUSERRL X JOIN KLROLE R ON R.ID = X.ROLEID
      WHERE X.USERID = ? AND R.ACTIVE = 'Y' ORDER BY R.NAME`, [user.id]);
  const names = roles.map((r) => r.name);
  // Has every right here for being one there
  if (!user.company.main && all.some((g) => g.code === 'admin' && g.may === 'Y') && !roles.some((r) => r.isadmin === 'Y')) names.push('Administrator of the main company');
  return {
    ...user, roles: names,
    rights: new Set(all.filter((g) => g.may === 'Y').map((g) => g.code)), names: new Map(all.map((g) => [g.code, g.name])),
  };
}

// Go to another company, for a signed-in browser
async function enter(user, companyId) {
  if (!(await companiesOf(user.id)).some((c) => c.id === companyId)) throw new Problem(403, 'You have no role in that company.', 'company');
  await db.change(`UPDATE KLSESS SET COMPID = ${Number(companyId)} WHERE ID = ? AND KIND = 'S'`, [user.session]);
}

// For a token to a company they aren't in now: their rights there count
async function mustMakeTokens(user, companyId) {
  const [there] = (await companiesOf(user.id)).some((c) => c.id === companyId)
    ? await db.query('SELECT LIBRARY FROM KLCOMP WHERE ID = ?', [companyId]) : [];
  const may = there && await db.within(there.library, () => db.query("SELECT CODE FROM KLMAY WHERE USERID = ? AND CODE = 'tokens.make'", [user.id]));
  if (!may || !may.length) throw new Problem(403, 'Your roles don\'t let you make a token in that company.', 'company');
}

const signOut = (user) => db.change('DELETE FROM KLSESS WHERE ID = ?', [user.session]);

module.exports = { SESSION_HOURS, signIn, setPassword, whoIs, companiesOf, enter, mustMakeTokens, signOut, startSession };
