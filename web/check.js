'use strict';
// Checks that what was sent has the right names, types and lengths. What
// is allowed beyond that is up to the RPG service programs.

const { Problem } = require('./problem');

// Column types, for the lists of fields in api.js
const text = (max, more = {}) => ({ kind: 'text', max, ...more });
const number = (whole, decimals = 0, more = {}) => ({ kind: 'number', whole, decimals, ...more });
const date = (more = {}) => ({ kind: 'date', ...more });
const lines = (fields) => ({ kind: 'lines', fields });
const list = (of, most, more = {}) => ({ kind: 'list', of, most, ...more });

const BLANK = { text: '', number: 0, date: '0001-01-01' };

function isDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const day = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(day.getTime()) && day.toISOString().startsWith(value) && value >= '0001-01-01';
}

function one(spec, value, name) {
  const missing = value === undefined || value === null || value === '';
  if (missing) {
    if (spec.required) throw new Problem(422, spec.required === true ? `${name} is missing.` : spec.required, name);
    return spec.default !== undefined ? spec.default : BLANK[spec.kind];
  }
  if (spec.kind === 'text') {
    if (typeof value !== 'string') throw new Problem(422, `${name} must be text.`, name);
    // Raw is for passwords, which are taken exactly as typed
    const trimmed = spec.raw ? value : spec.long ? value.replace(/\r\n?/g, '\n').trim() : value.trim();
    if (trimmed.length > spec.max) throw new Problem(422, `Use at most ${spec.max} characters.`, name);
    // Long is for notes, which can have more than one line
    if (spec.long && /[\u0000-\u0008\u000b-\u001f]/.test(trimmed)) throw new Problem(422, 'Use plain text.', name);
    if (!spec.long && /[\u0000-\u001f]/.test(trimmed)) throw new Problem(422, 'Use one line of plain text.', name);
    if (spec.of && trimmed && !spec.of.includes(trimmed)) {
      throw new Problem(422, `${name} must be one of ${spec.of.join(', ')}.`, name);
    }
    return trimmed;
  }
  if (spec.kind === 'date') {
    if (!isDate(value)) throw new Problem(422, 'Type a date as YYYY-MM-DD.', name);
    return value;
  }
  // Text is taken too, as the web page sends what was typed
  const plain = String(value).trim();
  if (!/^-?\d*\.?\d*$/.test(plain) || !/\d/.test(plain)) throw new Problem(422, 'Type a number.', name);
  const [whole, part = ''] = plain.replace('-', '').split('.');
  if (whole.replace(/^0+/, '').length > spec.whole) throw new Problem(422, 'That number is too large.', name);
  if (part.replace(/0+$/, '').length > spec.decimals) {
    throw new Problem(422, spec.decimals ? `Use at most ${spec.decimals} decimals.` : 'Use a whole number.', name);
  }
  return Number(plain);
}

function check(fields, body) {
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new Problem(400, 'Send a JSON object.');
  }
  for (const name of Object.keys(body)) {
    if (!Object.hasOwn(fields, name)) throw new Problem(422, `There is no field called ${name.slice(0, 40)}.`);
  }
  const clean = {};
  for (const [name, spec] of Object.entries(fields)) {
    if (spec.kind === 'list') {
      const values = body[name] === undefined ? [] : body[name];
      if (!Array.isArray(values)) throw new Problem(422, `${name} must be a list.`, name);
      if (values.length > spec.most) throw new Problem(422, `There can be up to ${spec.most} ${name}.`, name);
      clean[name] = values.map((value) => one(spec.of, value, name));
      continue;
    }
    if (spec.kind !== 'lines') {
      clean[name] = one(spec, body[name], name);
      continue;
    }
    const list = body[name] === undefined ? [] : body[name];
    if (!Array.isArray(list)) throw new Problem(422, `${name} must be a list.`, name);
    if (list.length > 40) throw new Problem(422, 'There can be up to 40 lines.', name);
    clean[name] = list.map((line, i) => {
      try {
        return check(spec.fields, line);
      } catch (error) {
        if (error instanceof Problem) error.field = `line${i + 1}`;
        throw error;
      }
    });
  }
  return clean;
}

module.exports = { text, number, date, lines, list, check, isDate };
