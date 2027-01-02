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

// Each company has its own users, passwords and sessions, in its own library.
// So signing in tries every company, and someone is let into those where the
// password is right. A name alone never lets anyone into another one. One
// secret then goes for all of these, with a session in each
const companies = async () => (await db.query("SELECT ID, LIBRARY, NAME FROM KLCOMP WHERE ACTIVE = 'Y' ORDER BY ID"))
  .map((c) => ({ id: +c.id, library: c.library.trim(), name: c.name.trim() || c.library.trim() }));

// Run this in every company, and leave out those that gave nothing. One that
// can't be reached, such as one whose library is gone, doesn't stop the rest
async function everywhere(run) {
  const all = await Promise.all((await companies()).map((company) => db.within(company.library, async () => {
    try {
      return await run(company);
    } catch (error) {
      if (error instanceof Problem) throw error;
      console.error(new Date().toISOString(), `Company ${company.library} can't be used:`, error);
      return null;
    }
  })));
  return all.filter(Boolean);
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

// Counted before the check, so that trying many at once doesn't help. False
// if they are locked out
async function countTry(user) {
  return user.locked !== 'Y' && await db.change(
    `UPDATE KLWEBPW
        SET FAILS = CASE WHEN LOCKUNTIL IS NOT NULL THEN 1 ELSE FAILS + 1 END,
            LOCKUNTIL = CASE WHEN LOCKUNTIL IS NULL AND FAILS + 1 >= ${MAX_FAILS}
                             THEN CURRENT TIMESTAMP + ${LOCK_MINUTES} MINUTES END
      WHERE USERID = ? AND (LOCKUNTIL IS NULL OR LOCKUNTIL <= CURRENT TIMESTAMP)`, [user.id]) === 1;
}

const newSecret = (kind) => (kind === 'T' ? 'keel_' : '') + crypto.randomBytes(32).toString('hex');

async function startSession(userId, kind, name, expires, secret = newSecret(kind)) {
  await db.change(
    `INSERT INTO KLSESS (HASH, USERID, KIND, NAME, EXPIRES)
     VALUES (?, ?, ?, ?, CURRENT TIMESTAMP + ${expires})`, [sha256(secret), userId, kind, name]);
  return secret;
}

// A browser's cookie says which company it is in, and then its secret
const cookieFor = (companyId, secret) => `${companyId}.${secret}`;

// They come in where there was no problem, in the first one of these
function letIn(tries, secret, problem) {
  const first = tries.find((one) => one.good);
  if (first) return cookieFor(first.company.id, secret);
  throw tries.some((one) => one.locked) ? new Problem(429, LOCKED) : problem;
}

async function signIn(username, password) {
  const secret = newSecret('S');
  return letIn(await everywhere(async (company) => {
    await db.change('DELETE FROM KLSESS WHERE EXPIRES < CURRENT TIMESTAMP');
    const user = await findUser(username);
    if (user && !await countTry(user)) return { company, locked: true };
    const good = await passwordMatches(password, (user && user.pwhash) || await decoy);
    if (!user || !user.pwhash || !good) return { company };
    await db.change('UPDATE KLWEBPW SET FAILS = 0, LOCKUNTIL = NULL WHERE USERID = ?', [user.id]);
    await startSession(user.id, 'S', '', `${SESSION_HOURS} HOURS`, secret);
    return { company, good: true };
  }), secret, new Problem(401, 'That user name and password don\'t go together.', 'password'));
}

// Set a password with the one-time code an administrator gave out, in the
// company the code is for. It also signs the user out everywhere else there
async function setPassword(username, code, password) {
  if ([...password].length < MIN_PASSWORD) {
    throw new Problem(422, `Use at least ${MIN_PASSWORD} characters.`, 'password');
  }
  const secret = newSecret('S');
  const typed = code.toUpperCase().replace(/[^0-9A-Z]/g, '');
  return letIn(await everywhere(async (company) => {
    const user = await findUser(username);
    if (user && !await countTry(user)) return { company, locked: true };
    const right = user && user.codeok === 'Y' && user.codehash.trim() !== ''
      && sameText(sha256(typed), user.codehash.trim().toLowerCase());
    if (!right) return { company };
    const used = await db.change(
      `UPDATE KLWEBPW
          SET PWHASH = ?, CODEHASH = '', CODEUNTIL = NULL, FAILS = 0, LOCKUNTIL = NULL
        WHERE USERID = ? AND CODEHASH = ?`, [await hashPassword(password), user.id, user.codehash]);
    if (used !== 1) return { company };
    await db.change('DELETE FROM KLSESS WHERE USERID = ?', [user.id]);
    await startSession(user.id, 'S', '', `${SESSION_HOURS} HOURS`, secret);
    return { company, good: true };
  }), secret, new Problem(401, 'That code doesn\'t work for this user. Codes last a day and work once.', 'code'));
}

// Who has this secret in the company whose library this is
async function holder(secret) {
  const [row] = await db.query(
    `SELECT U.ID, U.USERNAME, U.NAME, S.KIND, S.ID AS SESSION FROM KLSESS S JOIN KLUSER U ON U.ID = S.USERID
      WHERE S.HASH = ? AND S.EXPIRES > CURRENT TIMESTAMP AND U.ACTIVE = 'Y'`, [sha256(secret)]);
  return row && { ...row, id: +row.id, session: +row.session };
}

// Every company that a secret is good for, with who they are there
const placesOf = (secret) => everywhere(async (company) => {
  const user = await holder(secret);
  return user && { company, user };
});

// What a browser has in its cookie, or a program's token
async function whoIs(given, token) {
  const [, id, secret] = (token ? /^()(\S{1,100})$/ : /^(\d{1,9})\.([0-9a-f]{64})$/).exec(given || '') || [];
  if (!secret) return null;
  // A token is only in the company it is for
  const places = token ? await placesOf(secret) : (await companies()).filter((c) => c.id === +id).map((company) => ({ company }));
  if (!places.length) return null;
  const { company } = places[0];
  return db.within(company.library, async () => {
    const user = places[0].user || await holder(secret);
    return user ? withRights({ ...user, secret, company }) : null;
  });
}

// The companies someone signed in to. Who they are in another one is up to
// that one, so their id there is given too
const companiesOf = async (user) => (await placesOf(user.secret)).map(({ company, user: there }) => ({ ...company, userId: there.id }));

// What they may do in the company they are in. Asked each time, so a change
// of roles works at once
async function withRights(user) {
  const all = await db.query(
    `SELECT G.CODE, G.NAME, CASE WHEN M.CODE IS NULL THEN 'N' ELSE 'Y' END AS MAY
       FROM KLRIGHT G LEFT JOIN KLMAY M ON M.CODE = G.CODE AND M.USERID = ? ORDER BY G.SEQ`, [user.id]);
  const roles = await db.query(
    `SELECT R.NAME, R.ISADMIN FROM KLUSERRL X JOIN KLROLE R ON R.ID = X.ROLEID
      WHERE X.USERID = ? AND R.ACTIVE = 'Y' ORDER BY R.NAME`, [user.id]);
  return {
    ...user, roles: roles.map((r) => r.name),
    rights: new Set(all.filter((g) => g.may === 'Y').map((g) => g.code)), names: new Map(all.map((g) => [g.code, g.name])),
  };
}

const notThere = () => new Problem(403, 'You aren\'t signed in to that company. Sign out, then sign in with your password there.', 'company');

// Go to another company, for a signed-in browser. It gets a new cookie
async function enter(user, companyId) {
  if (!(await companiesOf(user)).some((c) => c.id === companyId)) throw notThere();
  return cookieFor(companyId, user.secret);
}

// A token works in one company only. In one they aren't in now, their rights
// there count
async function makeToken(user, name, companyId) {
  const there = (await companiesOf(user)).find((c) => c.id === companyId);
  if (!there) throw notThere();
  return db.within(there.library, async () => {
    const may = await db.query("SELECT CODE FROM KLMAY WHERE USERID = ? AND CODE = 'tokens.make'", [there.userId]);
    if (!may.length) throw new Problem(403, 'Your roles don\'t let you make a token in that company.', 'company');
    return startSession(there.userId, 'T', name, '180 DAYS');
  });
}

const signOut = (user) => everywhere(() => db.change('DELETE FROM KLSESS WHERE HASH = ?', [sha256(user.secret)]));

module.exports = { SESSION_HOURS, signIn, setPassword, whoIs, companiesOf, enter, makeToken, signOut };
