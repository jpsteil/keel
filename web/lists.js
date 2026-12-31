'use strict';
// The lists of the web page: any search of them, sorted, in groups, and a
// page at a time. Everything asked for is checked against the list's own
// fields, and only values that were checked get into the SQL.

const { Problem } = require('./problem');
const { isDate } = require('./check');

const PAGE = 80;
const MOST = 500;
const CONDITIONS = 40;

const like = (value) => `%${value.replace(/[!%_]/g, '!$&')}%`;
const wrong = (message) => new Problem(422, message);
const COMPARE = { is: '=', isnt: '<>', ge: '>=', le: '<=', gt: '>', lt: '<' };

// The first and last day of 2026, 2026-Q4, 2026-12 or 2026-12-31
function period(value) {
  const [, year, quarter, month, day] = /^(\d{4})(?:-Q([1-4])|-(\d\d)(?:-(\d\d))?)?$/.exec(value) || [];
  if (!year || year === '0000') return null;
  if (day) return isDate(value) ? [value, value] : null;
  if (month && (month < '01' || month > '12')) return null;
  const from = month ? +month : quarter ? quarter * 3 - 2 : 1;
  const to = month ? +month : quarter ? quarter * 3 : 12;
  const two = (n) => String(n).padStart(2, '0');
  // Dates are compared as text, so the 31st will do for every month
  return [`${year}-${two(from)}-01`, `${year}-${two(to)}-31`];
}

const PARTS = {
  day: (d) => d,
  month: (d) => `SUBSTR(${d}, 1, 7)`,
  quarter: (d) => `SUBSTR(${d}, 1, 4) CONCAT CASE WHEN SUBSTR(${d}, 6, 2) <= '03' THEN '-Q1' WHEN SUBSTR(${d}, 6, 2) <= '06' THEN '-Q2' WHEN SUBSTR(${d}, 6, 2) <= '09' THEN '-Q3' ELSE '-Q4' END`,
  year: (d) => `SUBSTR(${d}, 1, 4)`,
};

const count = (value, most, otherwise) => {
  if (value === undefined || value === '') return otherwise;
  if (!/^\d{1,7}$/.test(value) || +value > most) throw wrong(`Use a number up to ${most}.`);
  return +value;
};

// A list is { sql, key, sort, fields, archived }. A field is its type (text,
// number or date), or { type, sum, sql } for one worked out from the others.
// gone has the names of the amounts this person may not see. Nor may they
// search, sort or group by them, as that would tell
async function listing(read, { sql, key = 'id', sort, fields, archived = true }, query, gone) {
  const field = (name) => {
    if (typeof name !== 'string' || !Object.hasOwn(fields, name)) throw wrong(`There is no field called ${String(name).slice(0, 40)}.`);
    if (gone.has(name)) throw new Problem(403, `Your roles don't let you see ${name}.`);
    const f = typeof fields[name] === 'string' ? { type: fields[name] } : fields[name];
    return { ...f, name, column: f.sql ? `(${f.sql})` : `X.${name.toUpperCase()}` };
  };

  const params = [];
  let conditions = 0;
  let active = false;
  // One is [field, how, value]
  const condition = (one) => {
    if (!Array.isArray(one) || one.length !== 3) throw wrong('A condition is [field, how, value].');
    if ((conditions += 1) > CONDITIONS) throw wrong('That is too much to search for at once.');
    const [name, how, value] = one;
    if (name === 'active') active = true;
    const f = field(name);
    if (f.match) {
      if (how !== 'is' || !/^\d{1,9}$/.test(String(value))) throw wrong(`Search ${name} for a number.`);
      return f.match(Number(value));
    }
    if (f.type === 'number') {
      const plain = String(value).trim();
      if (!COMPARE[how] || !/^-?\d{1,11}(\.\d{1,4})?$/.test(plain)) throw wrong(`Search ${name} for a number.`);
      return `${f.column} ${COMPARE[how]} ${plain}`;
    }
    if (typeof value !== 'string' || value.length > 60) throw wrong('Search for something shorter.');
    if (f.type === 'date') {
      if (how === 'in') {
        const days = period(value);
        if (!days) throw wrong('Use a day, month, quarter or year, such as 2026-12.');
        return `(${f.column} BETWEEN '${days[0]}' AND '${days[1]}')`;
      }
      if (!COMPARE[how] || !isDate(value)) throw wrong('Type a date as YYYY-MM-DD.');
      return `${f.column} ${COMPARE[how]} '${value}'`;
    }
    if (how === 'has' || how === 'hasnt') {
      params.push(like(value));
      return `UPPER(${f.column}) ${how === 'has' ? '' : 'NOT '}LIKE UPPER(CAST(? AS VARCHAR(130))) ESCAPE '!'`;
    }
    if (how !== 'is' && how !== 'isnt') throw wrong(`${name} can't be searched that way.`);
    params.push(value);
    return `${f.column} ${COMPARE[how]} CAST(? AS VARCHAR(60))`;
  };

  // Where is a list, and all in it must be so. Each of them is a list of
  // conditions, and one of those is enough
  let asked = [];
  try {
    asked = query.where ? JSON.parse(query.where) : [];
  } catch { /* said below */ asked = null; }
  if (!Array.isArray(asked) || !asked.every((any) => Array.isArray(any) && any.length)) throw wrong('Where is a list of lists of conditions, as JSON.');
  const all = asked.map((any) => `(${any.map(condition).join(' OR ')})`);
  // The archived ones only come when asked for
  if (archived && !active) all.push("X.ACTIVE = 'Y'");
  const from = `FROM (${sql}) X ${all.length ? `WHERE ${all.join(' AND ')}` : ''}`;

  const summed = Object.keys(fields).filter((name) => fields[name].sum && !gone.has(name)).map((name) => name.toUpperCase());
  const sums = (row) => Object.fromEntries(summed.map((name) => [name.toLowerCase(), Number(row[name.toLowerCase()] || 0)]));
  const [whole] = await read(`SELECT COUNT(*) AS COUNT${summed.map((name) => `, SUM(X.${name}) AS ${name}`).join('')} ${from}`, params);
  // Not called total: that is an amount, which is taken out for some
  const out = { count: whole.count, sums: sums(whole) };

  if (query.group) {
    const [name, part = 'month'] = query.group.split(':');
    const f = field(name);
    if (f.match || (f.type === 'date' ? !Object.hasOwn(PARTS, part) : query.group.includes(':'))) throw wrong('That can\'t be grouped by.');
    const by = f.type === 'date' ? PARTS[part](f.column) : f.column;
    const rows = await read(`SELECT Y.GROUPKEY, COUNT(*) AS COUNT${summed.map((n) => `, SUM(Y.${n}) AS ${n}`).join('')}
      FROM (SELECT ${by} AS GROUPKEY${summed.map((n) => `, X.${n}`).join('')} ${from}) Y
      GROUP BY Y.GROUPKEY ORDER BY Y.GROUPKEY ${f.type === 'date' ? 'DESC' : ''} LIMIT ${MOST}`, params);
    out.groups = rows.map((row) => {
      const value = f.type === 'number' ? Number(row.groupkey) : row.groupkey ?? '';
      // What to add to where, for only those in the group
      return { key: value, count: row.count, sums: sums(row), where: [[[name, f.type === 'date' ? 'in' : 'is', value]]] };
    });
    return out;
  }

  const order = query.sort || sort;
  const down = order.startsWith('-');
  const f = field(down ? order.slice(1) : order);
  if (f.match) throw wrong('That can\'t be sorted by.');
  const most = count(query.most, MOST, PAGE);
  const skip = count(query.skip, 9999999, 0);
  const worked = Object.entries(fields).filter(([, one]) => one.sql && one.show).map(([name, one]) => `, ${one.sql} AS ${name.toUpperCase()}`).join('');
  out.rows = await read(`SELECT X.*${worked} ${from}
    ORDER BY ${f.type === 'text' ? `UPPER(${f.column})` : f.column} ${down ? 'DESC' : ''}, X.${key.toUpperCase()} ${down ? 'DESC' : ''}
    LIMIT ${most} OFFSET ${skip}`, params);
  return out;
}

const QUERY = {
  where: 'What to look for, as JSON: a list in which all must be so. Each is a list of [field, how, value], of which one must be so. How: is, isnt, ge, le, gt, lt, has, hasnt, or in for a date (2026, 2026-Q4, 2026-12). Archived ones only come if active is in it',
  group: 'Give groups instead, by this field. For a date, date:day, date:month, date:quarter or date:year',
  sort: 'A field to sort by. With - before it, from high to low',
  skip: 'How many to skip',
  most: `How many to give, ${PAGE} if left out, up to ${MOST}`,
};

module.exports = { listing, QUERY };
