// The standard list, and its search box: search in a field, filters, groups
// and saved searches, all of which can be used together. The API does the
// searching, so it is over everything, not only what is on the screen.

import { me, page, h, icon, dropdown, tag, get, post, call, can, FORMATS, isHidden, dialog, ApiError } from './ui.js';
import { VIEWS } from './views.js';
import { show, say, act, link, stay, setWalk, oops } from './shell.js';

const PAGE = 80;
const PARTS = { year: 'Year', quarter: 'Quarter', month: 'Month', day: 'Day' };
const HOW = {
  text: { has: 'contains', hasnt: 'doesn\'t contain', is: 'is', isnt: 'is not' },
  number: { is: '=', isnt: '≠', gt: '>', ge: '≥', lt: '<', le: '≤' },
  date: { ge: 'from', le: 'up to', is: 'is', isnt: 'is not' },
  choice: { is: 'is', isnt: 'is not' },
};
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

// 2026-12 is December 2026
function periodName(value) {
  const [year, part, day] = value.split('-');
  if (day) return value;
  if (!part) return year;
  return part[0] === 'Q' ? `${part} ${year}` : `${MONTHS[part - 1]} ${year}`;
}
// The last three months, the quarters of this year, and three years
function periods() {
  const [year, month] = me.today.split('-').map(Number);
  const back = (n) => { const m = year * 12 + month - 1 - n; return `${Math.floor(m / 12)}-${String((m % 12) + 1).padStart(2, '0')}`; };
  return [[back(0), back(1), back(2)], ['Q1', 'Q2', 'Q3', 'Q4'].map((q) => `${year}-${q}`), [year, year - 1, year - 2].map(String)];
}

// ---- What is searched for ---------------------------------------

// A search is { facets, groups, sort, skip }. Each facet narrows it down.
// The values of one facet add up. It is all in the page's address, so that
// Back, bookmarks and links work
class Search {
  constructor(name) {
    this.name = name;
    this.view = VIEWS[name];
    this.fields = Object.fromEntries(Object.entries(this.view.fields).filter(([, f]) => can(f.needs)));
    this.filters = this.view.filters.flat();
    this.read(location.hash.split('?')[1] || this.favourites().find((one) => one.main)?.query || '');
  }

  read(query) {
    this.facets = [];
    this.groups = [];
    this.sort = this.view.sort;
    this.skip = 0;
    for (const [key, value] of new URLSearchParams(query)) {
      const [name, how] = key.split('.');
      const f = Object.hasOwn(this.fields, name) && this.fields[name];
      if (key === 'f') for (const id of value.split(',')) this.toggleFilter(id, true);
      else if (key === 'g') this.groups = value.split(',').filter((g) => this.mayGroup(g));
      else if (key === 'sort' && Object.hasOwn(this.fields, value.replace('-', ''))) this.sort = value;
      else if (key === 'skip') this.skip = Number(value) || 0;
      else if (key === 'c') {
        try {
          const { any, rules } = JSON.parse(value);
          if (rules.length && rules.every(([one]) => Object.hasOwn(this.fields, one))) this.facets.push({ type: 'custom', any: Boolean(any), rules });
        } catch { /* someone changed the address by hand */ }
      } else if (f) {
        // A number can bring its name along: 12~Blue Heron Marina
        const [code, text] = f.type === 'number' ? value.split(/~(.*)/) : [value];
        this.addField(name, how || (f.type === 'text' ? 'has' : 'is'), code, text);
      }
    }
  }

  write() {
    const q = new URLSearchParams();
    const ids = this.facets.filter((x) => x.type === 'filter').flatMap((x) => x.ids);
    if (ids.length) q.append('f', ids.join(','));
    for (const x of this.facets) {
      if (x.type === 'custom') q.append('c', JSON.stringify({ any: x.any, rules: x.rules }));
      if (x.type === 'field') for (const v of x.values) q.append(x.how === 'is' && this.fields[x.name].type === 'text' ? `${x.name}.is` : x.name, v.text ? `${v.value}~${v.text}` : v.value);
    }
    if (this.groups.length) q.append('g', this.groups.join(','));
    if (this.sort !== this.view.sort) q.append('sort', this.sort);
    if (this.skip) q.append('skip', this.skip);
    // Nothing at all is a choice too, where a saved search comes up by itself
    if (![...q].length && this.favourites().some((one) => one.main)) q.append('all', '1');
    return q.toString();
  }

  mayGroup(group) {
    const [name, part] = group.split(':');
    const f = Object.hasOwn(this.fields, name) && this.fields[name];
    return f && !f.only && (!part || (f.type === 'date' && Object.hasOwn(PARTS, part)));
  }

  addField(name, how, value, text) {
    let facet = this.facets.find((x) => x.type === 'field' && x.name === name && x.how === how);
    if (!facet) this.facets.push(facet = { type: 'field', name, how, values: [] });
    if (!facet.values.some((v) => v.value === value)) facet.values.push({ value, text });
    this.skip = 0;
  }

  toggleField(name, value) {
    const facet = this.facets.find((x) => x.type === 'field' && x.name === name && x.values.some((v) => v.value === value));
    if (!facet) return this.addField(name, 'is', value);
    facet.values = facet.values.filter((v) => v.value !== value);
    return this.tidy();
  }

  hasField(name, value) { return this.facets.some((x) => x.type === 'field' && x.name === name && x.values.some((v) => v.value === value)); }

  toggleFilter(id, only) {
    const group = this.view.filters.findIndex((list) => list.some((f) => f.id === id));
    if (group < 0) return;
    let facet = this.facets.find((x) => x.type === 'filter' && x.group === group);
    if (!facet) this.facets.push(facet = { type: 'filter', group, ids: [] });
    if (!facet.ids.includes(id)) facet.ids.push(id);
    else if (!only) facet.ids = facet.ids.filter((one) => one !== id);
    this.tidy();
  }

  hasFilter(id) { return this.facets.some((x) => x.type === 'filter' && x.ids.includes(id)); }

  toggleGroup(group) {
    this.groups = this.groups.includes(group) ? this.groups.filter((g) => g !== group) : [...this.groups, group];
    this.skip = 0;
  }

  tidy() {
    this.facets = this.facets.filter((x) => (x.ids || x.values || x.rules).length);
    this.skip = 0;
  }

  clear() { this.facets = []; this.groups = []; this.skip = 0; }

  // As the API takes it: all of these, and one of what is in each
  where() {
    return this.facets.flatMap((x) => {
      if (x.type === 'filter') return [x.ids.flatMap((id) => this.filters.find((f) => f.id === id).where)];
      if (x.type === 'field') return [x.values.map((v) => [x.name, this.fields[x.name].type === 'date' ? 'in' : x.how, v.value])];
      return x.any ? [x.rules] : x.rules.map((rule) => [rule]);
    });
  }

  groupName(group) {
    const [name, part] = group.split(':');
    return this.fields[name].label + (this.fields[name].type === 'date' ? `: ${PARTS[part || 'month'].toLowerCase()}` : '');
  }

  valueName(name, value) {
    const f = this.fields[name];
    if (value === '' || value === null) return 'None';
    return f.type === 'choice' ? f.options[value] || value : f.type === 'date' ? periodName(value) : String(value);
  }

  // What a facet says: [heading, values, what is between them]
  told(x) {
    if (x.type === 'filter') return [null, x.ids.map((id) => this.filters.find((f) => f.id === id).label), 'or'];
    if (x.type === 'field') return [this.fields[x.name].label, x.values.map((v) => v.text || this.valueName(x.name, v.value)), 'or'];
    return [null, x.rules.map(([name, how, value]) => `${this.fields[name].label} ${HOW[this.fields[name].type][how]} ${this.valueName(name, value)}`), x.any ? 'or' : 'and'];
  }

  // Saved searches. They came with who is signed in
  favourites() { return me.searches.filter((one) => one.list === this.name); }
}

// ---- The search box ---------------------------------------------

function searchBox(search, changed) {
  const chips = h('div', { class: 'chips' });
  const list = h('ul', { role: 'listbox', id: 'found', hidden: true, 'aria-label': 'Where to search' });
  let found = [];
  let at = 0;
  let turn = 0;
  const input = h('input', {
    type: 'text', role: 'combobox', 'aria-expanded': 'false', 'aria-controls': 'found', 'aria-autocomplete': 'list', 'aria-label': 'Search', placeholder: 'Search…', autocomplete: 'off', maxlength: 40,
    oninput: suggest,
    onblur: () => { list.hidden = true; },
    onfocus: () => { if (input.value.trim()) suggest(); },
    onkeydown: (e) => {
      if (e.key === 'Backspace' && !input.value) {
        if (search.groups.length) search.groups.pop(); else search.facets.pop();
        search.skip = 0;
        update();
      } else if (e.key === 'ArrowDown' && list.hidden && !input.value) { e.preventDefault(); panel.querySelector('button').click(); panel.querySelector('.menu button')?.focus(); } else if (!list.hidden) {
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); mark((at + (e.key === 'ArrowDown' ? 1 : found.length - 1)) % found.length); }
        if (e.key === 'Enter') { e.preventDefault(); take(found[at]); }
        if (e.key === 'Escape') { input.value = ''; list.hidden = true; }
        if (e.key === 'ArrowRight' && input.selectionStart === input.value.length && found[at]?.expand) { e.preventDefault(); expand(found[at]); }
      }
    },
  });

  function mark(n) {
    at = n;
    found.forEach((one, i) => one.node.setAttribute('aria-selected', String(i === n)));
    if (found[n]) { input.setAttribute('aria-activedescendant', found[n].node.id); found[n].node.scrollIntoView({ block: 'nearest' }); }
  }
  function take(one) {
    if (!one) return;
    one.take();
    input.value = '';
    list.hidden = true;
    update();
    input.focus();
  }
  function drawFound() {
    found.forEach((one, i) => {
      one.node = h('li', { role: 'option', id: `found${i}`, class: one.under ? 'under' : undefined, onmousedown: (e) => { e.preventDefault(); if (e.target.closest('button')) expand(one); else take(one); } },
        one.expand && h('button', { type: 'button', tabindex: -1, 'aria-label': 'Show which there are', class: one.open ? 'open' : undefined }, icon('right')), h('span', {}, one.say));
    });
    list.replaceChildren(...found.map((one) => one.node));
    list.hidden = !found.length;
    input.setAttribute('aria-expanded', String(!list.hidden));
  }
  function suggest() {
    turn += 1;
    const typed = input.value.trim();
    found = [];
    if (typed) {
      const like = (text) => text.toLowerCase().includes(typed.toLowerCase());
      for (const name of search.view.search) {
        const f = search.fields[name];
        if (!f) continue;
        if (f.type === 'number') {
          if (/^\d{1,9}$/.test(typed)) found.push({ say: [f.label, ': ', h('b', {}, typed)], take: () => search.addField(name, 'is', typed) });
        } else if (f.type === 'choice') {
          for (const [code, text] of Object.entries(f.options)) if (like(text)) found.push({ say: [f.label, ': ', h('b', {}, text)], take: () => search.addField(name, 'is', code) });
        } else found.push({ say: ['Search ', f.label, ' for ', h('b', {}, typed)], take: () => search.addField(name, 'has', typed), expand: f.pick && { name, typed } });
      }
      for (const f of search.filters) if (like(f.label) && !search.hasFilter(f.id)) found.push({ say: [icon('filter'), 'Filter: ', h('b', {}, f.label)], take: () => search.toggleFilter(f.id, true) });
      for (const g of search.view.groups) if (search.fields[g] && like(search.fields[g].label) && !search.groups.includes(g)) found.push({ say: [icon('group'), 'Group by ', h('b', {}, search.fields[g].label)], take: () => search.toggleGroup(g) });
    }
    drawFound();
    mark(0);
  }
  // The ones that have what was typed in their name
  async function expand(one) {
    const { name, typed } = one.expand;
    const mine = turn;
    const from = found.indexOf(one);
    if (one.open) {
      one.open = false;
      found = found.filter((x) => x.under !== one);
    } else {
      const { groups } = await get(`/lists/${search.name}`, { group: name, where: JSON.stringify([[[name, 'has', typed]]]) }).catch(() => ({ groups: [] }));
      if (mine !== turn) return;
      one.open = true;
      const under = groups.slice(0, 8).map((g) => ({ under: one, say: [g.key || 'None', h('small', {}, String(g.count))], take: () => search.addField(name, 'is', g.key) }));
      found.splice(from + 1, 0, ...(under.length ? under : [{ under: one, say: 'None of them', take: () => {} }]));
    }
    drawFound();
    mark(from);
  }

  // Filters, groups and saved searches
  const opened = new Set();
  const tick = (text, on, onclick) => h('button', { type: 'button', role: 'menuitemcheckbox', 'aria-checked': String(on), onclick: () => { onclick(); update(); } }, icon('check'), text);
  const more = (key, text, ...content) => h('details', { open: opened.has(key), ontoggle: (e) => { if (e.target.open) opened.add(key); else opened.delete(key); } }, h('summary', {}, text), content);
  const panel = dropdown(icon('down'), (close) => {
    const saved = search.favourites();
    const name = h('input', { type: 'text', maxlength: 40, 'aria-label': 'Name of this search', placeholder: 'Name of this search', onkeydown: (e) => { if (e.key === 'Enter') { e.preventDefault(); save(); } } });
    const main = h('input', { type: 'checkbox' });
    const save = async () => {
      const called = name.value.trim();
      if (!called) { name.focus(); return; }
      const body = { list: search.name, name: called, query: search.write().replace(/^all=1$/, ''), main: main.checked ? 'Y' : 'N' };
      try { me.searches = await post('/searches', body); } catch (error) { oops(error); return; }
      opened.delete('save');
      update();
    };
    return h('div', { class: 'columns' },
      h('div', {}, h('h3', {}, icon('filter'), 'Filters'),
        search.view.filters.map((group) => h('div', { class: 'part' }, group.map((f) => tick(f.label, search.hasFilter(f.id), () => search.toggleFilter(f.id))))),
        (search.view.dates || []).map((d) => h('div', { class: 'part' }, more(`d${d}`, search.fields[d].label, periods().map((group) => h('div', { class: 'part' }, group.map((p) => tick(periodName(p), search.hasField(d, p), () => search.toggleField(d, p)))))))),
        h('div', { class: 'part' }, h('button', { type: 'button', onclick: () => { close(); custom(search, update); } }, 'Custom filter…'))),
      h('div', {}, h('h3', {}, icon('group'), 'Group by'),
        search.view.groups.map((g) => (search.fields[g].type === 'date'
          ? more(`g${g}`, search.fields[g].label, Object.entries(PARTS).map(([part, text]) => tick(text, search.groups.includes(`${g}:${part}`), () => search.toggleGroup(`${g}:${part}`))))
          : tick(search.fields[g].label, search.groups.includes(g), () => search.toggleGroup(g))))),
      h('div', {}, h('h3', {}, icon('star'), 'Favourites'),
        saved.map((one) => h('div', { class: 'saved' },
          h('button', { type: 'button', onclick: () => { search.read(one.query); close(); update(); } }, one.name, one.main && h('small', {}, 'Default')),
          h('button', { type: 'button', class: 'plain', 'aria-label': `Remove ${one.name}`, title: 'Remove', onclick: async () => {
            try { me.searches = await call('DELETE', `/searches/${one.id}`); } catch (error) { oops(error); return; }
            update();
          } }, icon('close')))),
        more('save', 'Save this search', h('div', { class: 'keep' }, name, h('label', {}, main, 'Use it when the list opens'), h('button', { type: 'button', class: 'main', onclick: save }, 'Save')))));
  }, { name: 'Filters, groups and favourites', cls: 'finder', wide: true });

  const cross = (text, onclick) => h('button', { type: 'button', 'aria-label': `Remove ${text}`, onclick: () => { onclick(); update(); input.focus(); } }, icon('close'));
  function draw() {
    const between = (values, word) => values.flatMap((v, i) => (i ? [h('i', {}, ` ${word} `), v] : [v]));
    chips.replaceChildren(...search.facets.map((x) => {
      const [heading, values, word] = search.told(x);
      return h('span', { class: 'chip' }, h('b', {}, heading || icon('filter')), h('span', {}, between(values, word)),
        cross(values.join(` ${word} `), () => { search.facets = search.facets.filter((one) => one !== x); search.skip = 0; }));
    }), ...(search.groups.length ? [h('span', { class: 'chip group' }, h('b', {}, icon('group')), h('span', {}, between(search.groups.map((g) => search.groupName(g)), '›')),
      cross('groups', () => { search.groups = []; search.skip = 0; }))] : []));
    input.placeholder = search.facets.length || search.groups.length ? '' : 'Search…';
  }
  function update() { draw(); panel.refresh(); changed(); }
  draw();
  const node = h('div', { class: 'searchbox', role: 'search', onclick: (e) => { if (e.target === node || e.target === chips) input.focus(); } }, icon('search'), chips, input, list, panel);
  node.draw = draw;
  node.input = input;
  return node;
}

// Any field, any way of comparing
function custom(search, done) {
  const rows = h('div', { class: 'rules' });
  const names = Object.keys(search.fields);
  const options = (list, chosen) => list.map(([value, text]) => h('option', { value, selected: value === chosen }, text));
  function add() {
    const holder = h('span');
    const how = h('select', { 'aria-label': 'How' });
    const which = h('select', { 'aria-label': 'Field', onchange: fill }, options(names.map((n) => [n, search.fields[n].label])));
    const row = h('div', { class: 'rule' }, which, how, holder, h('button', { type: 'button', class: 'plain', 'aria-label': 'Remove rule', onclick: () => { if (rows.children.length > 1) row.remove(); } }, icon('close')));
    function fill() {
      const f = search.fields[which.value];
      how.replaceChildren(...options(Object.entries(HOW[f.type]).slice(0, f.only ? 1 : 9)));
      holder.replaceChildren(f.type === 'choice' ? h('select', { 'aria-label': 'Value' }, options(Object.entries(f.options)))
        : h('input', { 'aria-label': 'Value', type: f.type === 'date' ? 'date' : 'text', maxlength: 60, inputmode: f.type === 'number' ? 'decimal' : undefined, value: f.type === 'date' ? me.today : '' }));
    }
    row.read = () => [which.value, how.value, holder.firstChild.value.trim()];
    fill();
    rows.append(row);
  }
  add();
  const any = h('select', { 'aria-label': 'All or any' }, options([['', 'all of these'], ['Y', 'any of these']]));
  dialog('Custom filter', {
    wide: true, fields: [], button: 'Add the filter',
    more: [h('p', { class: 'match' }, 'Show what matches ', any), rows, h('button', { type: 'button', onclick: add }, 'Add a rule')],
    save: async () => {
      const rules = [...rows.children].map((row) => row.read());
      for (const [name, , value] of rules) {
        const f = search.fields[name];
        if (f.type === 'number' && !/^-?\d{1,11}(\.\d{1,4})?$/.test(value)) throw new ApiError(422, { message: `Type a number for ${f.label}.` });
        if (f.type === 'date' && !value) throw new ApiError(422, { message: `Choose a date for ${f.label}.` });
      }
      search.facets.push({ type: 'custom', any: any.value === 'Y', rules });
      search.skip = 0;
      done();
    },
  });
}

// ---- The list ---------------------------------------------------

function shown(col, row) {
  const v = row[col.name];
  if (col.value) { const got = col.value(row); return got && tag(...got); }
  if (col.none && !v) return tag(...col.none);
  if (col.tag) return tag(col.options[v] || v, col.tag[v]);
  if (v === null || v === undefined) return '';
  const text = FORMATS[col.format] ? FORMATS[col.format].format(v) : col.options ? col.options[v] || v : String(v);
  const late = col.late && col.late(row);
  return late ? h('span', { class: 'late' }, `${text} ${late}`) : text;
}

// Text that a spreadsheet would take for a formula gets a ' before it
const csv = (v) => { const text = typeof v === 'string' && /^[=+\-@\t]/.test(v) ? `'${v}` : String(v ?? ''); return /[",\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text; };
function download(name, cols, rows) {
  const lines = [cols.map((c) => csv(c.label)), ...rows.map((r) => cols.map((c) => csv(c.options ? c.options[r[c.name]] || r[c.name] : r[c.name])))];
  const url = URL.createObjectURL(new Blob([`\ufeff${lines.map((l) => l.join(',')).join('\r\n')}\r\n`], { type: 'text/csv' }));
  h('a', { href: url, download: `${name} ${me.today}.csv` }).click();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}

export async function listPage(name) {
  const search = new Search(name);
  const { view } = search;
  const key = view.key || 'id';
  const { signal } = page.gone;
  const to = view.link || ((r) => `${name}/${r[key]}`);
  const archiving = view.right && (view.archive || `${view.right}.archive`);
  const cols = view.columns.map((c) => (Array.isArray(c) ? c : [c, {}])).map(([field, more]) => ({ name: field, ...view.fields[field], ...more }))
    .filter((c) => can(c.needs));
  const lead = cols.findIndex((c) => c.sum) < 0 ? cols.length : cols.findIndex((c) => c.sum);

  const box = h('div', { class: 'list' });
  const pager = h('div', { class: 'pager' });
  const picked = h('div', { class: 'picked', hidden: true });
  const chosen = new Map();
  let turn = 0;
  let total = 0;

  const ask = (where, more) => get(`/lists/${name}`, { where: where.length && JSON.stringify(where), ...more });

  // ---- Rows
  const amounts = (sums) => cols.slice(lead).map((c) => h('td', { class: FORMATS[c.format] ? 'num' : undefined }, c.sum && !isHidden(sums[c.name]) ? FORMATS[c.format].format(sums[c.name]) : ''));
  function rowOf(row) {
    const tick = h('input', { type: 'checkbox', 'aria-label': `Choose ${row[cols[0].name]}`, onchange: () => { choose(tr, tick.checked); } });
    const href = `#/${to(row)}`;
    const tr = h('tr', { class: 'link', 'data-id': String(row[key]), onclick: (e) => { if (!e.target.closest('a, input, .tick')) { remember(); location.hash = href; } } },
      h('td', { class: 'tick', onclick: (e) => { if (e.target !== tick) { tick.checked = !tick.checked; choose(tr, tick.checked); } } }, tick),
      cols.map((c, i) => h('td', { class: [FORMATS[c.format] && 'num', c.wide && 'wide'].filter(Boolean).join(' ') || undefined }, i ? shown(c, row) : h('a', { href, onclick: remember }, shown(c, row) || 'Open'))));
    tr.row = row;
    tr.tick = tick;
    return tr;
  }
  const remember = () => { if (!view.link) setWalk(name, [...box.querySelectorAll('tr[data-id]')].map((tr) => tr.dataset.id)); };

  // The rows of a group, or the groups in it
  async function inside(where, groups, depth, skip = 0) {
    if (groups.length) {
      const got = await ask(where, { group: groups[0] });
      return got.groups.map((g) => groupRow(g, where, groups, depth));
    }
    const got = await ask(where, { sort: search.sort, most: String(PAGE), skip: String(skip) });
    const rows = got.rows.map(rowOf);
    const left = got.count - skip - rows.length;
    if (left > 0) {
      const next = h('tr', { class: 'next' }, h('td', { colspan: cols.length + 1 }, h('button', { type: 'button', class: 'plain', onclick: async () => {
        const mine = turn;
        try {
          const added = await inside(where, [], depth, skip + PAGE);
          if (mine !== turn || !next.isConnected) return;
          next.kids = added;
          next.after(...added);
          next.hidden = true;
        } catch (error) { oops(error); }
      } }, `Show more (${left} left)`)));
      rows.push(next);
    }
    return rows;
  }
  function groupRow(g, where, groups, depth) {
    const [field] = groups[0].split(':');
    const text = search.valueName(field, g.key);
    let kids = null;
    let busy = false;
    const button = h('button', { type: 'button', class: 'plain', 'aria-expanded': 'false' }, icon('right'), h('span', {}, text), h('small', {}, `(${g.count})`));
    const tr = h('tr', { class: `groupline depth${Math.min(depth, 3)}`, onclick: async () => {
      if (kids) { tr.shut(); return; }
      if (busy) return;
      busy = true;
      const mine = turn;
      try {
        const got = await inside([...where, ...g.where], groups.slice(1), depth + 1);
        if (mine !== turn || !tr.isConnected) return;
        kids = got;
        tr.after(...kids);
        button.setAttribute('aria-expanded', 'true');
      } catch (error) { oops(error); } finally { busy = false; }
    } }, h('td', { colspan: lead + 1 }, button), amounts(g.sums));
    const drop = (rows) => { for (const one of rows) { one.shut?.(); if (one.kids) drop(one.kids); if (one.tick?.checked) choose(one, false); one.remove(); } };
    tr.shut = () => { if (kids) { drop(kids); kids = null; button.setAttribute('aria-expanded', 'false'); } };
    return tr;
  }

  // ---- Choosing some
  function choose(tr, on) {
    tr.tick.checked = on;
    tr.classList.toggle('chosen', on);
    if (on) chosen.set(tr.dataset.id, tr); else chosen.delete(tr.dataset.id);
    drawPicked();
  }
  function drawPicked() {
    const rows = [...chosen.values()].map((tr) => tr.row);
    picked.hidden = !rows.length;
    const everyone = box.querySelector('thead input');
    if (everyone) {
      const all = box.querySelectorAll('tr[data-id]').length;
      everyone.checked = rows.length > 0 && rows.length === all;
      everyone.indeterminate = rows.length > 0 && rows.length < all;
    }
    const move = (how, text, about) => act(text, () => dialog(`${text} ${rows.length === 1 ? 'this' : `these ${rows.length}`}?`, {
      about, fields: [], button: text, save: async () => {
        const refused = [];
        for (const row of rows) {
          try { await post(`/${name}/${row[key]}/${how}`); } catch (error) { if (!(error instanceof ApiError)) throw error; refused.push(`${row[cols[0].name]}: ${error.message}`); }
        }
        const done = rows.length - refused.length;
        say(`${done} ${how === 'archive' ? 'archived' : 'brought back'}.${refused.length ? ` ${refused.length} could not be. ${refused.slice(0, 3).join(' ')}` : ''}`, refused.length ? 'bad' : 'good');
        page.render();
      },
    }));
    picked.replaceChildren(h('b', {}, `${rows.length} chosen`),
      ...[archiving && can(archiving) && rows.some((r) => r.active !== 'N') && move('archive', 'Archive', 'They leave the lists, but still count in stock and the books. You can bring them back.'),
        archiving && can(archiving) && rows.some((r) => r.active === 'N') && move('restore', 'Bring back', 'They will be in the lists again.'),
        act('Export', () => download(view.title, cols.filter((c) => c.label), rows)),
        act('Clear', () => { for (const tr of [...chosen.values()]) choose(tr, false); })].filter(Boolean));
  }

  async function exportAll() {
    try {
      const rows = [];
      for (let skip = 0; skip < 20000; skip += 500) {
        const got = await ask(search.where(), { sort: search.sort, most: '500', skip: String(skip) });
        rows.push(...got.rows);
        if (rows.length >= got.count || !got.rows.length) break;
      }
      download(view.title, cols.filter((c) => c.label), rows);
    } catch (error) { oops(error); }
  }

  // ---- The whole of it
  function head() {
    const sorted = search.sort.replace('-', '');
    return h('thead', {}, h('tr', {},
      h('th', { class: 'tick' }, h('input', { type: 'checkbox', 'aria-label': 'Choose all on this page', onchange: (e) => { const on = e.target.checked; for (const tr of box.querySelectorAll('tr[data-id]')) choose(tr, on); } })),
      cols.map((c) => h('th', { class: FORMATS[c.format] ? 'num' : undefined, 'aria-sort': c.name === sorted && (search.sort[0] === '-' ? 'descending' : 'ascending') },
        view.fields[c.name] ? h('button', { type: 'button', class: 'plain', onclick: () => {
          search.sort = c.name === sorted && search.sort[0] !== '-' ? `-${c.name}` : c.name;
          search.skip = 0;
          changed();
        } }, c.label) : c.label))));
  }
  async function load() {
    const mine = (turn += 1);
    box.classList.add('busy');
    const grouped = search.groups.length > 0;
    const got = await ask(search.where(), grouped ? { group: search.groups[0] } : { sort: search.sort, most: String(PAGE), skip: String(search.skip) });
    if (mine !== turn || signal.aborted) return;
    if (!grouped && !got.rows.length && search.skip) { search.skip = 0; changed(); return; }
    box.classList.remove('busy');
    chosen.clear();
    drawPicked();
    total = got.count;
    const lines = grouped ? got.groups.map((g) => groupRow(g, search.where(), search.groups, 0)) : got.rows.map(rowOf);
    const searching = search.facets.length > 0;
    box.replaceChildren(lines.length
      ? h('div', { class: 'scroll' }, h('table', {}, head(), h('tbody', {}, lines), lead < cols.length && total > 1 && h('tfoot', {}, h('tr', {}, h('td', { colspan: lead + 1 }), amounts(got.sums)))))
      : h('div', { class: 'nothing' }, h('p', {}, searching ? 'Nothing matches that search.' : 'There is nothing here yet.'), searching && act('Clear the search', () => { search.clear(); finder.draw(); changed(); })));
    const step = (by, text, picture) => h('button', { type: 'button', 'aria-label': text, title: text, disabled: by < 0 ? search.skip === 0 : search.skip + PAGE >= total,
      onclick: () => { search.skip = Math.max(0, search.skip + by); changed(); } }, icon(picture));
    pager.replaceChildren(...(grouped ? [h('span', {}, `${total} in ${lines.length} ${lines.length === 1 ? 'group' : 'groups'}`)]
      : [h('span', {}, total ? `${search.skip + 1}–${search.skip + lines.length} of ${total}` : '0'), step(-PAGE, 'The page before', 'left'), step(PAGE, 'The next page', 'right')]));
  }
  // New from the orders of one customer is an order for that customer
  const add = view.add && can(view.add) && (!view.mainOnly || me.company.main) && link('New', `#/${name}/new`, true);
  const aim = () => {
    const party = search.facets.filter((x) => x.type === 'field' && x.name === view.newFor && x.how === 'is');
    const one = party.length === 1 && party[0].values.length === 1 && party[0].values[0].value;
    if (add) add.setAttribute('href', `#/${name}/new${one ? `?${new URLSearchParams({ [view.newFor]: one })}` : ''}`);
  };
  aim();
  function changed() {
    aim();
    const query = search.write();
    stay(`#/${name}${query ? `?${query}` : ''}`);
    load().catch((error) => { if (!signal.aborted) oops(error); });
  }

  const finder = searchBox(search, changed);
  await load();
  if (signal.aborted) return;
  show(view.title, {
    left: add,
    menu: h('button', { type: 'button', 'data-closes': true, onclick: exportAll }, 'Export all of these'),
    center: finder, right: pager,
  }, picked, box);
  if (matchMedia('(pointer: fine)').matches) finder.input.focus();
}
