// Keel's web page. Everything it shows and does goes through the REST
// API at /api, so it can do nothing that the API doesn't allow.

let me = null;
let flash = null;          // a message for the next page
const root = document.getElementById('app');

// ---- Small tools ------------------------------------------------

// h('td', { class: 'num' }, 'text', node): text is never read as HTML
// A link to a page this person may not see is only its text
function h(tag, attrs = {}, ...children) {
  if (tag === 'a' && attrs.href && !mayOpen(attrs.href)) return h('span', {}, ...children);
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(attrs)) {
    if (value === undefined || value === null || value === false) continue;
    if (name.startsWith('on')) node.addEventListener(name.slice(2), value);
    else if (name === 'value') node.value = value;
    else node.setAttribute(name, value === true ? '' : value);
  }
  node.append(...children.flat(3).filter((c) => c !== null && c !== undefined && c !== false));
  return node;
}

class ApiError extends Error {
  constructor(status, { message, field }) {
    super(message || 'Keel could not be reached.');
    this.status = status;
    this.field = field || '';
  }
}

async function call(method, path, body) {
  let res;
  try {
    res = await fetch(`/api${path}`, {
      method, headers: { ...(body && { 'Content-Type': 'application/json' }), ...(me && { 'X-Keel-Company': me.company.id }) }, body: body && JSON.stringify(body),
    });
  } catch {
    throw new ApiError(0, { message: 'Keel could not be reached. Is the tunnel still open?' });
  }
  const out = await res.json().catch(() => ({}));
  if (res.ok) return out;
  if (res.status === 401 && me) {
    me = null;
    signInPage('You were signed out. Sign in again.');
  }
  throw new ApiError(res.status, out);
}
const get = (path, query = {}) => {
  const used = Object.entries(query).filter(([, v]) => v);
  return call('GET', path + (used.length ? `?${new URLSearchParams(used)}` : ''));
};
const post = (path, body) => call('POST', path, body);
const put = (path, body) => call('PUT', path, body);

const fixed = (least, most) => new Intl.NumberFormat('en-US', { minimumFractionDigits: least, maximumFractionDigits: most });
const FORMATS = { money: fixed(2, 2), qty: fixed(0, 3), cost: fixed(2, 4), parts: fixed(0, 4) };
// Amounts someone may not see aren't sent. They are undefined here
const isHidden = (n) => n === undefined || Number.isNaN(n);
const money = (n) => (isHidden(n) ? undefined : FORMATS.money.format(n));
const cost = (n) => (isHidden(n) ? undefined : FORMATS.cost.format(n));
const qty = (n) => FORMATS.qty.format(n);
// All of these rights, with a space between
const can = (rights) => !rights || rights.split(' ').every((right) => me && me.rights.includes(right));
// What it takes to open each page. The API checks it again
const SEES = {
  customers: 'customers.see', orders: 'orders.see', shipments: 'shipments.see', invoices: 'invoices.see', receivables: 'invoices.see money.credit',
  vendors: 'vendors.see', 'purchase-orders': 'pos.see', receipts: 'receipts.see', bills: 'bills.see', payables: 'bills.see money.cost',
  items: 'items.see', 'work-orders': 'work.see', accounts: 'accounts.see', entries: 'entries.see', balances: 'accounts.see money.books',
  users: 'admin', roles: 'admin', 'all-tokens': 'admin', settings: 'settings.see',
};
const mayOpen = (to) => !to.startsWith('#/') || can(SEES[to.split(/[/?]/)[1]]);

// ---- What the codes mean ----------------------------------------

const tag = (text, tone = '') => h('span', { class: `tag ${tone}` }, text);
const STATUS = {
  order: { O: ['Open', 'warn'], H: ['On hold', 'bad'], S: ['Shipped', 'good'], X: ['Cancelled'] },
  po: { O: ['Open', 'warn'], R: ['Received', 'good'], X: ['Cancelled'] },
  work: { O: ['Open', 'warn'], I: ['Parts issued', 'warn'], D: ['Done', 'good'], X: ['Cancelled'] },
};
const status = (kind) => (row) => tag(...(STATUS[kind][row.status] || [row.status]));
const active = (row) => (row.active === 'Y' ? 'Yes' : tag('No'));
const ACCOUNT_TYPES = { A: 'Asset', L: 'Liability', E: 'Equity', I: 'Income', X: 'Expense' };
const ITEM_TYPES = { B: 'Bought', M: 'Made here' };
const MOVES = { R: 'Received', S: 'Shipped', A: 'Adjusted', I: 'Issued to work order', P: 'Made' };

// ---- Tables -----------------------------------------------------

// A column is [heading, name of a value or a function of the row, format]
function cell(row, [, value, format]) {
  const v = typeof value === 'function' ? value(row) : row[value];
  if (FORMATS[format] && typeof v === 'number') return h('td', { class: 'num' }, FORMATS[format].format(v));
  if (format === 'id') return h('td', {}, String(v));
  return h('td', { class: format === 'wide' ? 'wide' : undefined }, v === null || v === undefined ? '' : v);
}

function table(rows, columns, { link, foot, empty = 'Nothing here yet.' } = {}) {
  if (!rows.length) return h('div', { class: 'scroll' }, h('div', { class: 'empty' }, empty));
  // A column with nothing but hidden amounts isn't shown
  columns = columns.filter(([, value]) => rows.some((row) => !isHidden(typeof value === 'function' ? value(row) : row[value])));
  if (typeof foot === 'function') foot = foot(columns.length);
  return h('div', { class: 'scroll' }, h('table', {},
    h('thead', {}, h('tr', {}, columns.map(([name, , format]) => h('th', { class: FORMATS[format] ? 'num' : undefined }, name)))),
    h('tbody', {}, rows.map((row) => {
      const cells = columns.map((column) => cell(row, column));
      const to = link && mayOpen(link(row)) && link(row);
      if (!to) return h('tr', {}, cells);
      // The first cell is a real link, for the keyboard
      const text = [...cells[0].childNodes];
      cells[0].replaceChildren(h('a', { href: to }, text.length ? text : 'Open'));
      return h('tr', { class: 'link', onclick: (e) => { if (!e.target.closest('a')) location.hash = to; } }, cells);
    })),
    foot && h('tfoot', {}, foot)));
}

const facts = (...list) => h('div', { class: 'card' }, h('dl', {}, list.filter((one) => one && one[1] !== undefined).map(([name, value]) =>
  h('div', {}, h('dt', {}, name), h('dd', {}, value === '' || value === null ? '–' : value)))));

const totalRow = (columns, label, value) => !isHidden(value) && h('tr', {}, h('td', { colspan: columns - 1 }, label), h('td', { class: 'num' }, money(value)));

// ---- Forms ------------------------------------------------------

// Fields are { name, label, type, max, options, hint, value }
function field(f, value) {
  let input;
  if (f.type === 'choice') {
    input = h('select', { name: f.name }, Object.entries(f.options).map(([v, text]) => h('option', { value: v, selected: v === value }, text)));
  } else if (f.type === 'pick') {
    const picker = pick(f.from, value || null, { name: f.name });
    input = picker;
  } else if (f.type === 'ticks') {
    // Options are { value, label, about, group }
    let group = '';
    return h('fieldset', { class: 'ticks', name: f.name }, h('legend', {}, f.label), f.hint && h('small', {}, f.hint),
      f.options.map((o) => [o.group && o.group !== group && h('h3', {}, group = o.group),
        h('label', {}, h('input', { type: 'checkbox', value: String(o.value), checked: (value || []).includes(o.value) }), h('span', {}, o.label, o.about && h('small', {}, o.about)))]));
  } else {
    input = h('input', {
      name: f.name, value: value ?? '', maxlength: f.max, required: f.required, autocomplete: f.autocomplete || 'off',
      type: ['date', 'password'].includes(f.type) ? f.type : 'text', inputmode: f.type === 'number' ? 'decimal' : undefined, readonly: f.readonly,
    });
  }
  return h('label', { class: 'field' }, h('span', {}, f.label), input, f.hint && h('small', {}, f.hint));
}

const valueOf = (form, f) => {
  const input = form.querySelector(`[name="${f.name}"]`);
  if (f.type === 'pick') return Number(input.dataset.id || 0);
  if (f.type === 'ticks') return f.options.filter((o) => input.querySelector(`input[value="${CSS.escape(String(o.value))}"]`).checked).map((o) => o.value);
  return f.type === 'password' ? input.value : input.value.trim();
};

function showProblem(form, error) {
  for (const bad of form.querySelectorAll('[aria-invalid]')) bad.removeAttribute('aria-invalid');
  for (const bad of form.querySelectorAll('tr.bad')) bad.classList.remove('bad');
  const note = form.querySelector('.problem');
  note.replaceChildren(error ? h('p', { class: 'note bad', role: 'alert' }, error.message) : '');
  if (!error || !error.field) return;
  const line = /^line(\d+)$/.exec(error.field);
  const row = line && [...form.querySelectorAll('tr[data-used]')][line[1] - 1];
  const input = row ? row.querySelector('input') : form.querySelector(`[name="${CSS.escape(error.field)}"]`);
  if (row) row.classList.add('bad');
  if (input) {
    if (!row) input.setAttribute('aria-invalid', 'true');
    input.focus();
  }
}

// A form that runs save and shows what is wrong. More is what goes
// between the fields and the buttons
function form({ fields, values = {}, more = [], button = 'Save', cancel, save }) {
  const go = h('button', { class: 'main' }, button);
  const node = h('form', {
    novalidate: true,
    onsubmit: async (e) => {
      e.preventDefault();
      if (go.disabled) return;
      go.disabled = true;
      showProblem(node, null);
      try {
        await save(Object.fromEntries(fields.map((f) => [f.name, valueOf(node, f)])));
      } catch (error) {
        if (!(error instanceof ApiError)) throw error;
        showProblem(node, error);
      } finally {
        go.disabled = false;
      }
    },
  },
  h('div', { class: 'problem' }),
  h('div', { class: 'fields' }, fields.map((f) => field(f, values[f.name] ?? f.value))),
  more,
  h('div', { class: 'buttons' }, go, cancel && h('button', { type: 'button', onclick: cancel }, 'Cancel')));
  return node;
}

function dialog(title, options) {
  const box = h('dialog', { class: options.wide ? 'wide' : undefined, 'aria-label': title, onclose: () => box.remove() });
  box.append(h('h2', {}, title), options.about ? h('p', { class: 'muted' }, options.about) : '',
    form({ ...options, cancel: () => box.close(), save: async (values) => { await options.save(values); box.close(); } }));
  document.body.append(box);
  box.showModal();
  return box;
}

// Choose from a list as you type. The web's F4
const SOURCES = {
  customer: { path: '/customers', id: 'id', show: (r) => r.name, more: (r) => `No. ${r.id}` },
  vendor: { path: '/vendors', id: 'id', show: (r) => r.name, more: (r) => `No. ${r.id}` },
  item: { path: '/items', id: 'sku', show: (r) => r.sku, more: (r) => `${r.name}, ${qty(r.onhand)} in stock` },
  made: { path: '/items', query: { type: 'M' }, id: 'sku', show: (r) => r.sku, more: (r) => r.name },
  account: { path: '/accounts', id: 'acctno', show: (r) => String(r.acctno), more: (r) => r.name },
};
let pickers = 0;

function pick(from, chosen, { name, onpick = () => {}, label } = {}) {
  const source = SOURCES[from];
  const listId = `pick${++pickers}`;
  const list = h('ul', { role: 'listbox', id: listId, hidden: true });
  let found = [];
  let at = -1;
  let turn = 0;
  let timer = 0;
  const input = h('input', {
    name, role: 'combobox', autocomplete: 'off', 'aria-expanded': 'false', 'aria-controls': listId, 'aria-label': label,
    value: chosen ? chosen.text : '', placeholder: 'Type to search',
    oninput: () => { input.dataset.id = ''; clearTimeout(timer); timer = setTimeout(open, 180); },
    onfocus: () => { if (!input.value) open(); },
    onblur: close,
    onkeydown: (e) => {
      if (e.key === 'F4' || (e.key === 'ArrowDown' && list.hidden)) { e.preventDefault(); open(true); return; }
      if (list.hidden) { if (e.key === 'Escape') close(); return; }
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault();
        mark((at + (e.key === 'ArrowDown' ? 1 : found.length - 1) + found.length) % found.length);
      } else if (e.key === 'Enter' && at >= 0) { e.preventDefault(); take(found[at]); } else if (e.key === 'Escape') { e.preventDefault(); close(); }
    },
  });
  if (chosen) input.dataset.id = chosen.id;

  function mark(n) {
    at = n;
    [...list.children].forEach((li, i) => li.setAttribute('aria-selected', String(i === n)));
    list.children[n]?.scrollIntoView({ block: 'nearest' });
  }
  function close() { turn += 1; clearTimeout(timer); list.hidden = true; input.setAttribute('aria-expanded', 'false'); }
  function take(row) {
    input.value = source.show(row);
    input.dataset.id = row[source.id];
    close();
    onpick(row);
  }
  async function open(all = false) {
    const mine = ++turn;
    const search = all === true && input.dataset.id ? '' : input.value.trim();
    try {
      found = (await get(source.path, { ...source.query, search })).slice(0, 50);
    } catch { return; }
    if (mine !== turn || document.activeElement !== input) return;
    list.replaceChildren(...found.map((row) => h('li', {
      role: 'option', onmousedown: (e) => { e.preventDefault(); take(row); },
    }, source.show(row), h('small', {}, source.more(row)))));
    if (!found.length) list.append(h('li', { class: 'muted' }, 'Nothing found'));
    const box = input.getBoundingClientRect();
    list.hidden = false;
    list.style.left = `${box.left}px`;
    list.style.top = box.bottom + 262 > innerHeight && box.top > 262 ? `${box.top - list.offsetHeight - 4}px` : `${box.bottom}px`;
    input.setAttribute('aria-expanded', 'true');
    at = -1;
    if (search && found.length) mark(0);
  }
  addEventListener('scroll', close, { passive: true, capture: true, signal: pageGone.signal });
  // The input carries the choice. The list is beside it
  const wrap = h('div', { class: 'pick' }, input, list);
  wrap.input = input;
  return wrap;
}

// Lines of an order, entry or parts list. Columns are
// { name, label, from (a picker) or number, fill(row, set) }
function lineEditor(columns, rows, { total, least = 3 } = {}) {
  const body = h('tbody');
  const sum = h('td', { class: 'num' });
  const read = () => [...body.children].map((tr) => {
    const values = Object.fromEntries(columns.map((c) => [c.name, tr.inputs[c.name].value.trim()]));
    const used = Object.values(values).some((v) => v !== '');
    if (used) tr.dataset.used = ''; else delete tr.dataset.used;
    return used ? values : null;
  }).filter(Boolean);
  const change = () => { if (total) sum.textContent = total(read()); };

  function add(values = {}) {
    const inputs = {};
    const about = h('td', { class: 'wide muted' }, values.name || '');
    const set = (name, value) => { if (!inputs[name].value) inputs[name].value = value; };
    const cells = columns.map((c) => {
      if (c.from) {
        const picker = pick(c.from, values[c.name] ? { id: values[c.name], text: String(values[c.name]) } : null, {
          label: c.label, onpick: (row) => { about.textContent = row.name; c.fill?.(row, set); change(); },
        });
        inputs[c.name] = picker.input;
        picker.input.addEventListener('input', () => { about.textContent = ''; });
        return h('td', { class: 'what' }, picker);
      }
      inputs[c.name] = h('input', { inputmode: 'decimal', value: values[c.name] ?? '', 'aria-label': c.label, oninput: change });
      return h('td', { class: 'num' }, inputs[c.name]);
    });
    cells.splice(1, 0, about);
    const tr = h('tr', {}, cells, h('td', {}, h('button', {
      type: 'button', class: 'plain', 'aria-label': 'Remove line', title: 'Remove line', onclick: () => { tr.remove(); change(); },
    }, '✕')));
    tr.inputs = inputs;
    body.append(tr);
  }
  rows.forEach(add);
  while (body.children.length < Math.max(least, rows.length)) add();
  change();
  const heads = [columns[0].label, 'Name', ...columns.slice(1).map((c) => c.label)];
  const node = h('div', {},
    h('div', { class: 'scroll' }, h('table', { class: 'edit' },
      h('thead', {}, h('tr', {}, heads.map((name, i) => h('th', { class: i > 1 ? 'num' : undefined }, name)), h('th'))),
      body, total && h('tfoot', {}, h('tr', {}, h('td', { colspan: columns.length }, 'Total'), sum, h('td'))))),
    h('button', { type: 'button', onclick: () => { add(); body.lastChild.querySelector('input').focus(); } }, 'Add a line'));
  return { node, read };
}

// ---- Pages ------------------------------------------------------

let pageGone = new AbortController();

const MENU = [
  ['', [['home', 'At a glance']]],
  ['Sales', [['customers', 'Customers'], ['orders', 'Sales orders'], ['shipments', 'Shipments'], ['invoices', 'Invoices'], ['receivables', 'Who owes what']]],
  ['Purchasing', [['vendors', 'Vendors'], ['purchase-orders', 'Purchase orders'], ['receipts', 'Receipts'], ['bills', 'Bills'], ['payables', 'What we owe']]],
  ['Stock', [['items', 'Items'], ['work-orders', 'Work orders']]],
  ['Accounting', [['accounts', 'Accounts'], ['entries', 'Journal entries'], ['balances', 'Trial balance']]],
  ['Keel', [['users', 'Users'], ['roles', 'Roles'], ['settings', 'Company settings'], ['all-tokens', 'Tokens']]],
];

function show(title, buttons, ...content) {
  const here = location.hash.split(/[/?]/)[1] || 'home';
  const note = flash && h('p', { class: `note ${flash.tone}`, role: 'status' }, flash.text);
  flash = null;
  document.title = `${title} – Keel`;
  root.replaceChildren(h('div', { class: 'frame' },
    h('nav', { 'aria-label': 'Main' },
      h('a', { class: 'brand', href: '#/home' }, h('img', { src: '/keel.svg', alt: '' }), h('span', {}, 'Keel', me.companies.length < 2 && me.company.name && h('small', {}, me.company.name))),
      me.companies.length > 1 && companyChooser(),
      MENU.map(([group, links]) => {
        const mine = links.filter(([to]) => can(SEES[to]));
        return mine.length ? [group && h('h2', {}, group),
          mine.map(([to, name]) => h('a', { href: `#/${to}`, 'aria-current': to === here && 'page' }, name))] : [];
      }),
      h('div', { class: 'who' },
        h('a', { href: '#/account', 'aria-current': here === 'account' && 'page' }, me.name),
        h('a', { href: '#/home', onclick: signOut }, 'Sign out'))),
    h('main', {}, h('div', { class: 'head' }, h('h1', {}, title), buttons), note, content)));
}

// For those who may go into more than one company
function companyChooser() {
  const box = h('select', { 'aria-label': 'Company', onchange: async () => {
    try {
      await put('/session', { company: Number(box.value) });
      me = await get('/session');
      history.replaceState(null, '', '#/home');
      render();
    } catch (error) { oops(error); }
  } }, me.companies.map((c) => h('option', { value: c.id }, c.name)));
  box.value = me.company.id;
  return box;
}

const say = (text, tone = 'good') => { flash = { text, tone }; };
const go = (hash) => { if (location.hash === hash) render(); else location.hash = hash; };
const link = (text, to, main) => mayOpen(to) && h('a', { class: `button ${main ? 'main' : ''}`, href: to }, text);
const act = (text, onclick, main) => h('button', { class: main ? 'main' : undefined, onclick }, text);

// A question before something that can't be undone
const ask = (title, about, button, path, then) => dialog(title, {
  about, fields: [], button, save: async () => { const out = await post(path); then(out); },
});

const pages = {};

// Archive a record, or bring it back. Nothing is ever deleted
function archiver(path, right, record, what, id = record.id) {
  if (!can(`${right}.archive`)) return null;
  if (record.active === 'N') {
    return act('Bring back', async () => {
      try { await post(`${path}/${id}/restore`); say(`${what} is back in the lists.`); render(); } catch (error) { oops(error); }
    });
  }
  return act('Archive', () => ask(`Archive ${what}?`, 'It leaves the lists, but still counts in stock and the books. You can bring it back.',
    'Archive', `${path}/${id}/archive`, () => { say(`${what} was archived.`); render(); }));
}
const archivedNote = (record) => record.active === 'N' && h('p', { class: 'note' }, 'This is archived.');

function listPage(name, { title, path = `/${name}`, columns, search, filter, add, empty, archived = true, row = (r) => `#/${name}/${r.id}` }) {
  pages[name] = async (_, query) => {
    const box = h('div');
    let turn = 0;
    const load = async () => {
      const mine = ++turn;
      const rows = await get(path, query);
      if (mine === turn) {
        box.replaceChildren(table(rows, columns, { link: row, empty: query.search ? 'Nothing matches that.' : empty }),
          rows.length === 500 ? h('p', { class: 'muted' }, 'Only the first 500 are shown. Search to see others.') : '');
      }
    };
    const set = (key, value) => {
      if (value) query[key] = value; else delete query[key];
      const text = new URLSearchParams(query).toString();
      history.replaceState(null, '', `#/${name}${text ? `?${text}` : ''}`);
      load().catch(oops);
    };
    let timer;
    await load();
    show(title, add && can(add[2]) && (name !== 'users' || me.company.main) && link(add[0], add[1], true),
      (search || filter || archived) && h('div', { class: 'tools' },
        search && h('input', {
          type: 'search', placeholder: search, 'aria-label': search, value: query.search || '', maxlength: 40,
          oninput: (e) => { clearTimeout(timer); timer = setTimeout(() => set('search', e.target.value.trim()), 250); },
        }),
        filter && h('select', { 'aria-label': 'Show', onchange: (e) => set(filter.name, e.target.value) },
          Object.entries(filter.options).map(([value, text]) => h('option', { value, selected: value === (query[filter.name] || '') }, text))),
        archived && h('select', { 'aria-label': 'Current or archived', onchange: (e) => set('archived', e.target.value) },
          [['', 'Current'], ['Y', 'Archived']].map(([value, text]) => h('option', { value, selected: value === (query.archived || '') }, text)))),
      box);
  };
}

// Pages for one record that is shown as a form. Fields may be a function
// that gets them. A field with needs is only for those with that right
function recordPage(name, { what, path = `/${name}`, fields, extra, right, id = 'id', title = (r) => r.name, may = () => can(right ? `${right}.change` : 'admin') }) {
  const mine = async () => (typeof fields === 'function' ? await fields() : fields).filter((f) => can(f.needs));
  const save = (list, old) => async (values) => {
    for (const f of list) if (f.type === 'number' && values[f.name] === '') values[f.name] = 0;
    if (!old) {
      const made = await post(path, values);
      say(`${title(made)} was added.`);
      go(`#/${name}/${made[id]}`);
    } else {
      for (const f of list) if (f.readonly) delete values[f.name];
      const now = await put(`${path}/${old[id]}`, { active: old.active, ...values, changed: old.changed });
      say(`${title(now)} was changed.`);
      render();
    }
  };
  const told = (f, value) => {
    if (f.type !== 'ticks') return f.options ? f.options[value] : String(value || '–');
    return f.options.filter((o) => value.includes(o.value)).map((o) => o.label).join(', ') || '–';
  };
  pages[`${name}/new`] = async () => {
    const list = await mine();
    show(`Add ${what}`, null, h('div', { class: 'card' },
      form({ fields: list.map((f) => ({ ...f, readonly: false })), save: save(list, null), cancel: () => history.back() })));
  };
  pages[`${name}/one`] = async ([key]) => {
    const [record, list] = await Promise.all([get(`${path}/${key}`), mine()]);
    const more = extra ? await extra(record) : {};
    show(title(record), [more.buttons, right && archiver(path, right, record, title(record), record[id])], right && archivedNote(record), more.before,
      h('div', { class: 'card' }, may(record)
        ? form({ fields: list, values: record, save: save(list, record) })
        : h('dl', {}, list.map((f) => h('div', {}, h('dt', {}, f.label), h('dd', {}, told(f, record[f.name])))))),
      more.after, record.changedby && h('p', { class: 'muted' }, `Last changed ${record.changed.slice(0, 10)} by ${record.changedby}`));
  };
}

const YES_NO = { Y: 'Yes', N: 'No' };
const dateField = (label = 'Date', more = {}) => ({ name: 'date', label, type: 'date', value: me.today, ...more });

pages.home = async () => {
  const s = await get('/summary');
  // Only what this person may see was sent
  const tile = (value, text, to, more) => value !== undefined
    && h('a', { class: 'tile', href: to }, h('b', {}, value), text, more && h('div', {}, h('small', { class: 'late' }, more)));
  const tiles = (title, list) => list.some(Boolean) && [h('h2', {}, title), h('div', { class: 'tiles' }, list)];
  const work = tiles('To do', [
    tile(s.ordersopen, 'sales orders to ship', '#/orders?status=O', s.ordersheld ? `${s.ordersheld} more on credit hold` : ''),
    tile(s.toinvoice, 'shipments to invoice', '#/shipments?todo=Y'),
    tile(s.posopen, 'purchase orders to come', '#/purchase-orders?status=O'),
    tile(s.tobill, 'receipts without a bill', '#/receipts?todo=Y'),
    tile(s.workopen, 'work orders unfinished', '#/work-orders?todo=Y'),
    tile(s.lowstock, 'items to reorder', '#/items?low=Y')]);
  const sums = tiles('Money', [
    tile(money(s.cash), 'cash', '#/balances'),
    tile(money(s.owedtous), 'owed to us', '#/receivables', s.owedtouslate ? `${money(s.owedtouslate)} late` : ''),
    tile(money(s.weowe), 'we owe', '#/payables', s.weowelate ? `${money(s.weowelate)} late` : ''),
    tile(money(s.stockvalue), 'in stock', '#/items')]);
  show('At a glance', null, work, sums, !work && !sums && h('p', {}, 'You have no roles that show anything yet. Ask a Keel administrator.'));
};

// Customers and vendors
const CONTACT = [
  { name: 'name', label: 'Name', max: 40 }, { name: 'contact', label: 'Contact', max: 40 },
  { name: 'phone', label: 'Phone', max: 20 }, { name: 'email', label: 'Email', max: 60 },
  { name: 'address', label: 'Address', max: 40 }, { name: 'city', label: 'City', max: 30 },
  { name: 'region', label: 'State', max: 20 }, { name: 'postcode', label: 'Postal code', max: 12 },
];
const ACTIVE_FIELD = { name: 'active', label: 'Active', type: 'choice', options: YES_NO, value: 'Y' };
const PARTNER_COLUMNS = [['Name', 'name', 'wide'], ['City', 'city'], ['Contact', 'contact'], ['Phone', 'phone']];

listPage('customers', { title: 'Customers', columns: PARTNER_COLUMNS, search: 'Search by name', add: ['Add a customer', '#/customers/new', 'customers.add'] });
recordPage('customers', {
  what: 'a customer', right: 'customers', fields: () => [...CONTACT,
    { name: 'creditlim', label: 'Credit limit', type: 'number', needs: 'money.credit', value: me.company.creditlim, hint: '0 means no credit' },
    { name: 'taxrate', label: 'Tax rate, %', type: 'number', value: me.company.taxrate }],
  extra: async (r) => ({ buttons: [link('Orders', `#/orders?search=${encodeURIComponent(r.name)}`), link('Invoices', `#/invoices?search=${encodeURIComponent(r.name)}`)] }),
});
listPage('vendors', { title: 'Vendors', columns: PARTNER_COLUMNS, search: 'Search by name', add: ['Add a vendor', '#/vendors/new', 'vendors.add'] });
recordPage('vendors', {
  what: 'a vendor', right: 'vendors', fields: () => [...CONTACT, { name: 'terms', label: 'Days to pay', type: 'number', value: me.company.terms, hint: 'From the date of the bill' }],
  extra: async (r) => ({ buttons: [link('Orders', `#/purchase-orders?search=${encodeURIComponent(r.name)}`), link('Bills', `#/bills?search=${encodeURIComponent(r.name)}`)] }),
});

// Items
listPage('items', {
  title: 'Items', search: 'Search by item or name', add: ['Add an item', '#/items/new', 'items.add'],
  filter: { name: 'low', options: { '': 'All', Y: 'Only those to reorder' } }, empty: 'No items to show.',
  columns: [['Item', 'sku'], ['Name', 'name', 'wide'], ['Type', (r) => ITEM_TYPES[r.type]],
    ['In stock', (r) => (r.active === 'Y' && r.onhand <= r.reorder ? h('span', { class: 'late' }, `${qty(r.onhand)} low`) : r.onhand), 'qty'],
    ['Unit', 'unit'], ['Average cost', 'cost', 'cost'], ['Price', 'price', 'money']],
});
recordPage('items', {
  what: 'an item', right: 'items', title: (r) => `${r.sku} ${r.name}`, fields: [
    { name: 'sku', label: 'Item', max: 20 }, { name: 'name', label: 'Name', max: 40 },
    { name: 'type', label: 'Type', type: 'choice', options: ITEM_TYPES, value: 'B' }, { name: 'unit', label: 'Unit', max: 6, value: 'EA' },
    { name: 'price', label: 'Price', type: 'number', needs: 'money.price' }, { name: 'reorder', label: 'Reorder at', type: 'number', hint: 'Low when stock is at or under this' }],
  extra: async (item) => {
    const [moves, parts] = await Promise.all([get(`/items/${item.id}/movements`), item.type === 'M' ? get(`/items/${item.id}/parts`) : []]);
    const adjust = () => dialog('Adjust stock', {
      about: `There are ${qty(item.onhand)} now. Type how many to add, or a number below 0 to take away.`,
      fields: [{ name: 'qty', label: 'Change', type: 'number' }, dateField(), { name: 'ref', label: 'Reason', max: 20 },
        can('money.cost') && { name: 'unitcost', label: 'Cost of each, when adding', type: 'number', hint: 'Blank means the average' }].filter(Boolean),
      button: 'Adjust',
      save: async (v) => { await post(`/items/${item.id}/stock`, { ...v, kind: 'A' }); say('Stock was adjusted.'); render(); },
    });
    const editParts = () => {
      const lines = lineEditor([{ name: 'sku', label: 'Item', from: 'item' }, { name: 'qty', label: 'For one' }], parts);
      dialog(`What one ${item.sku} is made of`, {
        wide: true, fields: [], more: [lines.node], save: async () => { await put(`/items/${item.id}/parts`, { lines: lines.read() }); say('The parts list was saved.'); render(); },
      });
    };
    return {
      buttons: [item.type === 'M' && can('items.parts') && act('Change parts list', editParts), can('items.stock') && act('Adjust stock', adjust)],
      before: facts(['In stock', `${qty(item.onhand)} ${item.unit}`], ['Average cost', cost(item.cost)], ['Worth', money(item.value)]),
      after: [
        item.type === 'M' && [h('h2', {}, 'Made of'), table(parts, [['Item', 'sku'], ['Name', 'name', 'wide'], ['For one', 'qty', 'parts'], ['In stock', 'onhand', 'qty']],
          { link: (r) => `#/items/${r.itemid}`, empty: 'It has no parts list yet.' })],
        h('h2', {}, 'In and out of stock'),
        table(moves, [['Date', 'date'], ['What', (r) => MOVES[r.kind]], ['Quantity', 'qty', 'qty'], ['Value', 'value', 'money'], ['Reference', 'ref'], ['By', 'movedby'],
          ['Entry', (r) => (r.entryid ? h('a', { href: `#/entries/${r.entryid}` }, String(r.entryid)) : '')]]),
      ],
    };
  },
});

// Sales and purchase orders have the same pages, with other words
function orderPages(name, o) {
  const amount = (list) => {
    const total = list.reduce((sum, l) => sum + Math.round((Number(l.qty) || 0) * (Number(l[o.price]) || 0) * 100) / 100, 0);
    return money(total);
  };
  const editor = (order) => {
    const lines = lineEditor([
      { name: 'sku', label: 'Item', from: 'item', fill: (item, set) => set(o.price, String(item[o.price])) },
      { name: 'qty', label: 'Quantity' }, { name: o.price, label: o.priceLabel }], order ? order.lines : [], { total: amount });
    return h('div', { class: 'card' }, form({
      fields: [{ name: o.party, label: o.partyLabel, type: 'pick', from: o.from }, dateField(), { name: 'ref', label: 'Their order number', max: 20 }],
      values: order ? { ...order, [o.party]: { id: order[o.party], text: order[o.partyName] } } : {},
      more: [h('h2', {}, 'Lines'), lines.node], cancel: () => history.back(),
      save: async (values) => {
        const body = { ...values, lines: lines.read() };
        const saved = order ? await put(`/${name}/${order.id}`, { ...body, changed: order.changed }) : await post(`/${name}`, body);
        say(saved.status === 'H' ? `Order ${saved.id} was saved on hold: it goes over the credit limit.` : `Order ${saved.id} was saved.`, saved.status === 'H' ? 'bad' : 'good');
        go(`#/${name}/${saved.id}`);
      },
    }));
  };
  listPage(name, {
    title: o.title, search: `Search by ${o.partyLabel.toLowerCase()}`, add: ['Add an order', `#/${name}/new`, `${o.right}.add`], filter: { name: 'status', options: o.statuses },
    columns: [['Order', 'id', 'id'], ['Date', 'date'], [o.partyLabel, o.partyName, 'wide'], ['Their number', 'ref'], ['Total', 'total', 'money'], ['Status', status(o.kind)]],
  });
  pages[`${name}/new`] = async () => show('Add an order', null, editor(null));
  pages[`${name}/change`] = async ([id]) => show(`Change order ${id}`, null, editor(await get(`/${name}/${id}`)));
  pages[`${name}/one`] = async ([id]) => {
    const order = await get(`/${name}/${id}`);
    const started = order.lines.some((l) => l[o.done] > 0);
    const move = () => {
      const left = order.lines.map((l) => ({ ...l, left: Number((l.qty - l[o.done]).toFixed(3)) }));
      const moveFields = o.moveFields.filter((f) => can(f.needs));
      const inputs = left.map((l) => h('input', { inputmode: 'decimal', value: String(l.left), 'aria-label': `${o.verb} ${l.sku}` }));
      dialog(`${o.verb} order ${id}`, {
        wide: true, fields: [dateField(), ...moveFields], button: o.verb,
        more: [h('div', { class: 'scroll' }, h('table', { class: 'edit' },
          h('thead', {}, h('tr', {}, h('th', {}, 'Item'), h('th', {}, 'Name'), h('th', { class: 'num' }, 'Left'), h('th', { class: 'num' }, o.now))),
          h('tbody', {}, left.map((l, i) => h('tr', { 'data-used': '' }, h('td', {}, l.sku), h('td', { class: 'wide' }, l.name), h('td', { class: 'num' }, qty(l.left)), h('td', { class: 'num' }, inputs[i]))))))],
        save: async (values) => {
          const made = await post(`/${name}/${id}/${o.move}`, { ...values, lines: inputs.map((input) => ({ qty: input.value.trim() })) });
          say(`${o.madeName} ${made.id} was made.`);
          go(`#/${o.madePage}/${made.id}`);
        },
      });
    };
    show(`${o.oneTitle} ${id}`, [
      order.status === 'H' && can(`${o.right}.release`) && act('Release from hold', () => ask(`Release order ${id}?`, 'It goes over the customer\'s credit limit.', 'Release', `/${name}/${id}/release`, () => { say('The order was released.'); render(); })),
      ['O', 'H'].includes(order.status) && can(`${o.right}.cancel`) && act('Cancel order', () => ask(`Cancel order ${id}?`, started ? `What has already been ${o.doneWord} stays as it is.` : 'Nothing on it has been handled yet.', 'Cancel the order', `/${name}/${id}/cancel`, () => { say('The order was cancelled.'); render(); })),
      ['O', 'H'].includes(order.status) && !started && can(`${o.right}.change`) && link('Change', `#/${name}/${id}/change`),
      !['O', 'H'].includes(order.status) && archiver(`/${name}`, o.right, order, `Order ${id}`),
      o.picks && order.status === 'O' && link('Picking list', `#/${name}/${id}/pick`),
      order.status === 'O' && can(o.moveRight) && act(o.verb, move, true)],
    archivedNote(order), facts([o.partyLabel, h('a', { href: `#/${o.partyPage}/${order[o.party]}` }, order[o.partyName])], ['Date', order.date], ['Their number', order.ref],
      ['Status', status(o.kind)(order)], ['Last changed', `${order.changed.slice(0, 10)} by ${order.changedby}`]),
    table(order.lines, [['Item', 'sku'], ['Name', 'name', 'wide'], ['Quantity', 'qty', 'qty'], [o.doneLabel, o.done, 'qty'], [o.priceLabel, o.price, o.format],
      ['Amount', (l) => Math.round(l.qty * l[o.price] * 100) / 100, 'money']], { link: (l) => `#/items/${l.itemid}`, foot: (n) => totalRow(n, 'Total', order.total) }));
  };
}
orderPages('orders', {
  right: 'orders', moveRight: 'orders.ship', picks: true, title: 'Sales orders', oneTitle: 'Sales order', kind: 'order', party: 'custid', partyName: 'custname', partyLabel: 'Customer', partyPage: 'customers', from: 'customer',
  price: 'price', priceLabel: 'Price', format: 'money', done: 'shipped', doneLabel: 'Shipped', doneWord: 'shipped', verb: 'Ship', move: 'ship', now: 'Ship now',
  madeName: 'Shipment', madePage: 'shipments', statuses: { '': 'All', O: 'Open', H: 'On hold', S: 'Shipped', X: 'Cancelled' },
  moveFields: [{ name: 'carrier', label: 'Carrier', max: 20 }, { name: 'tracking', label: 'Tracking', max: 30 }, { name: 'freight', label: 'Freight to charge', type: 'number', needs: 'money.price' }],
});

// What to take from the shelves for an order, to print
pages['orders/pick'] = async ([id]) => {
  const order = await get(`/orders/${id}/picking`);
  show(`Picking list for order ${id}`, [link('Back to the order', `#/orders/${id}`), act('Print', () => print(), true)],
    facts(['Customer', order.custname], ['Order date', order.date], ['Their number', order.ref], ['Printed', me.today]),
    table(order.lines, [['Item', 'sku'], ['Name', 'name', 'wide'], ['To pick', 'leftqty', 'qty'], ['Unit', 'unit'],
      ['In stock', (l) => (l.onhand < l.leftqty ? h('span', { class: 'late' }, `${qty(l.onhand)} short`) : l.onhand), 'qty'], ['Picked', () => '________']], { empty: 'Everything has shipped.' }));
};
orderPages('purchase-orders', {
  right: 'pos', moveRight: 'pos.receive', title: 'Purchase orders', oneTitle: 'Purchase order', kind: 'po', party: 'vendid', partyName: 'vendname', partyLabel: 'Vendor', partyPage: 'vendors', from: 'vendor',
  price: 'cost', priceLabel: 'Cost', format: 'cost', done: 'received', doneLabel: 'Received', doneWord: 'received', verb: 'Receive', move: 'receive', now: 'Received now',
  madeName: 'Receipt', madePage: 'receipts', statuses: { '': 'All', O: 'Open', R: 'Received', X: 'Cancelled' },
  moveFields: [{ name: 'ref', label: 'Packing slip', max: 20 }],
});

// Shipments and receipts, and turning them into invoices and bills
const LINES = (price, format) => [['Item', 'sku'], ['Name', 'name', 'wide'], ['Quantity', 'qty', 'qty'], [price === 'cost' ? 'Cost' : 'Price', price, format]];

listPage('shipments', {
  title: 'Shipments', filter: { name: 'todo', options: { '': 'All', Y: 'To invoice' } }, empty: 'No shipments to show.',
  columns: [['Shipment', 'id', 'id'], ['Date', 'date'], ['Order', 'orderid', 'id'], ['Customer', 'custname', 'wide'], ['Invoice', (r) => r.invoiceid ? String(r.invoiceid) : tag('To invoice', 'warn')]],
});
pages['shipments/one'] = async ([id]) => {
  const s = await get(`/shipments/${id}`);
  show(`Shipment ${id}`, [s.invoiceid > 0 && archiver('/shipments', 'shipments', s, `Shipment ${id}`), can('invoices.add') && !s.invoiceid && act('Invoice', () => dialog(`Invoice shipment ${id}`, {
    about: `It is due in ${me.company.invdays} days.`, fields: [dateField('Invoice date')], button: 'Post the invoice',
    save: async (v) => { const made = await post(`/shipments/${id}/invoice`, v); say(`Invoice ${made.id} was posted.`); go(`#/invoices/${made.id}`); },
  }), true)],
  archivedNote(s), facts(['Customer', h('a', { href: `#/customers/${s.custid}` }, s.custname)], ['Order', h('a', { href: `#/orders/${s.orderid}` }, String(s.orderid))],
    ['Shipped', `${s.date} by ${s.shippedby}`], ['Carrier', s.carrier], ['Tracking', s.tracking], ['Freight', money(s.freight)],
    ['Invoice', s.invoiceid ? h('a', { href: `#/invoices/${s.invoiceid}` }, String(s.invoiceid)) : 'Not yet']),
  table(s.lines, LINES('price', 'money')));
};

listPage('receipts', {
  title: 'Receipts', filter: { name: 'todo', options: { '': 'All', Y: 'Without a bill' } }, empty: 'No receipts to show.',
  columns: [['Receipt', 'id', 'id'], ['Date', 'date'], ['Order', 'poid', 'id'], ['Vendor', 'vendname', 'wide'], ['Goods', 'goods', 'money'], ['Bill', (r) => r.billid ? String(r.billid) : tag('No bill', 'warn')]],
});
pages['receipts/one'] = async ([id]) => {
  const r = await get(`/receipts/${id}`);
  show(`Receipt ${id}`, [r.billid > 0 && archiver('/receipts', 'receipts', r, `Receipt ${id}`), can('bills.add') && !r.billid && act('Enter the bill', () => dialog(`Bill for receipt ${id}`, {
    about: `At the costs on the order, the goods come to ${money(r.goods)}.`, button: 'Post the bill',
    fields: [{ name: 'ref', label: 'Number on their bill', max: 20 }, dateField('Bill date'), { name: 'goods', label: 'For goods', type: 'number', value: r.goods.toFixed(2) }, { name: 'freight', label: 'Freight, etc.', type: 'number' }],
    save: async (v) => { const made = await post(`/receipts/${id}/bill`, v); say(`Bill ${made.id} was posted. It is due on ${made.due}.`); go(`#/bills/${made.id}`); },
  }), true)],
  archivedNote(r), facts(['Vendor', h('a', { href: `#/vendors/${r.vendid}` }, r.vendname)], ['Order', h('a', { href: `#/purchase-orders/${r.poid}` }, String(r.poid))],
    ['Received', `${r.date} by ${r.receivedby}`], ['Packing slip', r.ref], ['Goods', money(r.goods)],
    ['Bill', r.billid ? h('a', { href: `#/bills/${r.billid}` }, String(r.billid)) : 'Not yet']),
  table(r.lines, LINES('cost', 'cost')));
};

// Invoices and bills
function owedPages(name, o) {
  listPage(name, {
    title: o.title, search: `Search by ${o.partyLabel.toLowerCase()}`, filter: { name: 'todo', options: { '': 'All', Y: 'Unpaid' } }, empty: `No ${name} to show.`,
    columns: [[o.one, 'id', 'id'], [o.partyLabel, o.partyName, 'wide'], ['Date', 'date'], ['Due', (r) => (r.late ? h('span', { class: 'late' }, `${r.due} late`) : r.due)],
      ['Total', 'total', 'money'], ['Still owed', 'owed', 'money']],
  });
  pages[`${name}/one`] = async ([id]) => {
    const d = await get(`/${name}/${id}`);
    const { owed } = d;
    show(`${o.one} ${id}`, [o.more && o.more(d), !(owed > 0) && archiver(`/${name}`, name, d, `${o.one} ${id}`), can(`${name}.pay`) && owed > 0 && act(o.pay, () => dialog(`${o.pay}: ${o.one.toLowerCase()} ${id}`, {
      about: `${money(owed)} is still owed.`, button: 'Post the payment',
      fields: [{ name: 'amount', label: 'Amount', type: 'number', value: owed.toFixed(2) }, dateField('Paid on'), { name: 'ref', label: 'Reference', max: 20, hint: 'Such as a check number' }],
      save: async (v) => { await post(`/${name}/${id}/payments`, v); say('The payment was posted.'); render(); },
    }), true)],
    archivedNote(d), facts([o.partyLabel, h('a', { href: `#/${o.partyPage}/${d[o.party]}` }, d[o.partyName])], ...o.facts(d), ['Date', d.date], ['Due', d.late ? h('span', { class: 'late' }, `${d.due} late`) : d.due],
      ['Entry', h('a', { href: `#/entries/${d.entryid}` }, String(d.entryid))], ['Posted by', d.postedby]),
    table(d.lines, LINES(o.price, o.format)),
    !isHidden(d.total) && h('div', { class: 'scroll' }, h('table', {}, h('tbody', {}, [['Goods', d.goods], ['Freight', d.freight], d.tax !== undefined && ['Tax', d.tax], ['Total', d.total], ['Paid', d.paid], d.credited > 0 && ['Credited', d.credited]].filter(Boolean)
      .map(([label, value]) => h('tr', {}, h('td', {}, label), h('td', { class: 'num' }, money(value))))), h('tfoot', {}, totalRow(2, 'Still owed', owed)))),
    h('h2', {}, 'Payments'),
    table(d.payments, [['Date', 'date'], ['Amount', 'amount', 'money'], ['Reference', 'ref'], ['By', 'postedby'], ['Entry', (p) => h('a', { href: `#/entries/${p.entryid}` }, String(p.entryid))]], { empty: 'None yet.' }), o.after && o.after(d));
  };
}
owedPages('invoices', {
  title: 'Invoices', one: 'Invoice', party: 'custid', partyName: 'custname', partyLabel: 'Customer', partyPage: 'customers', pay: 'Take a payment', price: 'price', format: 'money',
  facts: (d) => [['Order', h('a', { href: `#/orders/${d.orderid}` }, String(d.orderid))], ['Shipment', h('a', { href: `#/shipments/${d.shipid}` }, String(d.shipid))]],
  more: (d) => can('invoices.credit') && d.active === 'Y' && d.credited < d.total && act('Credit or void', () => dialog(`Credit or void invoice ${d.id}`, {
    about: `It comes off the ${money(d.owed)} still owed first. Anything over that is refunded. It can't be undone.`, button: 'Post the credit note',
    fields: [{ name: 'kind', label: 'What', type: 'choice', options: { C: 'Credit part of it', V: 'Void all of it' }, value: 'C' }, dateField(), { name: 'reason', label: 'Reason', max: 40 },
      { name: 'goods', label: 'Goods to credit', type: 'number', hint: 'For a part. Its tax is worked out' }, { name: 'freight', label: 'Freight to credit', type: 'number', hint: 'For a part' },
      { name: 'restock', label: 'Goods came back into stock', type: 'choice', options: { N: 'No', Y: 'Yes' }, value: 'N', hint: 'Only when all of it is voided' }],
    save: async (v) => {
      if (v.kind === 'V') { delete v.goods; delete v.freight; }
      await post(`/invoices/${d.id}/credit`, v);
      say(v.kind === 'V' ? 'The invoice was voided.' : 'The credit note was posted.');
      render();
    },
  })),
  after: (d) => d.credits.length > 0 && [h('h2', {}, 'Credit notes'), table(d.credits, [['Note', 'id', 'id'], ['Date', 'date'], ['What', (c) => (c.kind === 'V' ? 'Voided' : 'Credited')], ['Reason', 'reason', 'wide'],
    ['Amount', 'total', 'money'], ['Refunded', 'refund', 'money'], ['Back in stock', (c) => (c.restock === 'Y' ? 'Yes' : 'No')], ['By', 'postedby'],
    ['Entry', (c) => (c.entryid ? h('a', { href: `#/entries/${c.entryid}` }, String(c.entryid)) : '')]])],
});
owedPages('bills', {
  title: 'Bills', one: 'Bill', party: 'vendid', partyName: 'vendname', partyLabel: 'Vendor', partyPage: 'vendors', pay: 'Pay', price: 'cost', format: 'cost',
  facts: (d) => [['Their number', d.ref], ['Order', h('a', { href: `#/purchase-orders/${d.poid}` }, String(d.poid))], ['Receipt', h('a', { href: `#/receipts/${d.rcptid}` }, String(d.rcptid))]],
});

function agedPage(name, title, label, to) {
  pages[name] = async () => {
    const rows = await get(`/${name}`);
    const parts = ['notdue', 'to30', 'to60', 'over60', 'total'];
    const sum = (key) => rows.reduce((total, r) => total + r[key], 0);
    show(title, null, h('p', { class: 'muted' }, 'By how many days late it is.'),
      table(rows, [[label, 'name', 'wide'], ['Not due', 'notdue', 'money'], ['1–30', 'to30', 'money'], ['31–60', 'to60', 'money'], ['Over 60', 'over60', 'money'], ['Total', 'total', 'money']],
        { link: (r) => `#/${to}?todo=Y&search=${encodeURIComponent(r.name)}`, empty: 'Nothing is owed.', foot: rows.length > 0 && h('tr', {}, h('td', {}, 'In all'), parts.map((key) => h('td', { class: 'num' }, money(sum(key))))) }));
  };
}
agedPage('receivables', 'Who owes what', 'Customer', 'invoices');
agedPage('payables', 'What we owe', 'Vendor', 'bills');

// Work orders
listPage('work-orders', {
  title: 'Work orders', add: ['Add a work order', '#/work-orders/new', 'work.add'], filter: { name: 'todo', options: { '': 'All', Y: 'Unfinished' } }, empty: 'No work orders to show.',
  columns: [['Order', 'id', 'id'], ['Item', 'sku'], ['Name', 'name', 'wide'], ['Quantity', 'qty', 'qty'], ['Due', 'date'], ['Made', 'doneqty', 'qty'], ['Status', status('work')]],
});
pages['work-orders/new'] = async () => show('Add a work order', null, h('div', { class: 'card' }, form({
  fields: [{ name: 'item', label: 'Item to make', type: 'pick', from: 'made' }, { name: 'qty', label: 'Quantity', type: 'number' }, dateField('Due')],
  cancel: () => history.back(),
  save: async (v) => {
    const sku = document.querySelector('[name=item]').value.trim();
    const made = await post('/work-orders', { sku, qty: v.qty, date: v.date });
    say(`Work order ${made.id} was added.`);
    go(`#/work-orders/${made.id}`);
  },
})));
pages['work-orders/one'] = async ([id]) => {
  const w = await get(`/work-orders/${id}`);
  const step = (title, about, name, fields, button, done) => () => dialog(title, {
    about, fields, button, save: async (v) => { await post(`/work-orders/${id}/${name}`, v); say(done); render(); },
  });
  show(`Work order ${id}`, [
    ['D', 'X'].includes(w.status) && archiver('/work-orders', 'work', w, `Work order ${id}`),
    w.status === 'O' && can('work.cancel') && act('Cancel order', () => ask(`Cancel work order ${id}?`, 'Nothing has been taken out of stock for it.', 'Cancel the order', `/work-orders/${id}/cancel`, () => { say('The order was cancelled.'); render(); })),
    w.status === 'O' && can('work.issue') && act('Issue parts', step('Issue the parts', 'This takes all of them out of stock, or none if any is short.', 'issue', [dateField()], 'Issue', 'The parts were issued.'), true),
    w.status === 'I' && can('work.finish') && act('Finish', step('Finish the order', 'What was made goes into stock, at the cost of the parts.', 'finish', [{ name: 'qty', label: 'How many were made', type: 'number', value: String(w.qty) }, dateField()], 'Finish', 'The order is done.'), true)],
  archivedNote(w), facts(['Item', h('a', { href: `#/items/${w.itemid}` }, `${w.sku} ${w.name}`)], ['Quantity', qty(w.qty)], ['Due', w.date], ['Status', status('work')(w)], ['Made', qty(w.doneqty)], ['Cost of parts', money(w.cost)]),
  h('h2', {}, 'Parts'),
  table(w.parts, [['Item', 'sku'], ['Name', 'name', 'wide'], ['Needed', 'need', 'qty'],
    ['In stock', (p) => (w.status === 'O' && p.onhand < p.need ? h('span', { class: 'late' }, `${qty(p.onhand)} short`) : p.onhand), 'qty']], { link: (p) => `#/items/${p.itemid}` }));
};

// Accounting
listPage('accounts', {
  title: 'Accounts', search: 'Search by number or name', add: ['Add an account', '#/accounts/new', 'accounts.add'], row: (r) => `#/accounts/${r.acctno}`,
  columns: [['Account', 'acctno', 'id'], ['Name', 'name', 'wide'], ['Type', (r) => ACCOUNT_TYPES[r.type]]],
});
recordPage('accounts', {
  what: 'an account', right: 'accounts', id: 'acctno', title: (r) => `${r.acctno} ${r.name}`,
  fields: [{ name: 'acctno', label: 'Account number', max: 4, readonly: true, hint: '1000 to 9999' }, { name: 'name', label: 'Name', max: 40 },
    { name: 'type', label: 'Type', type: 'choice', options: ACCOUNT_TYPES, value: 'X' }],
  extra: async (r) => ({ buttons: link('Its entries', `#/entries?account=${r.acctno}`) }),
});
listPage('entries', {
  title: 'Journal entries', add: ['Add an entry', '#/entries/new', 'entries.add'], empty: 'No entries to show.',
  columns: [['Entry', 'id', 'id'], ['Date', 'date'], ['Description', 'descr', 'wide'], ['From', (r) => (r.source === 'MANUAL' ? 'By hand' : r.source[0] + r.source.slice(1).toLowerCase())],
    ['Amount', 'total', 'money'], ['', (r) => (r.reversedby ? tag('Reversed') : r.reverses ? tag('Reversal') : '')]],
});
pages['entries/new'] = async () => {
  const total = (list) => {
    const [debit, credit] = ['debit', 'credit'].map((side) => list.reduce((sum, l) => sum + (Number(l[side]) || 0), 0));
    return debit.toFixed(2) === credit.toFixed(2) ? `${money(debit)} both sides` : `${money(debit)} debit, ${money(credit)} credit`;
  };
  const lines = lineEditor([{ name: 'acctno', label: 'Account', from: 'account' }, { name: 'debit', label: 'Debit' }, { name: 'credit', label: 'Credit' }], [], { total, least: 4 });
  show('Add a journal entry', null, h('div', { class: 'card' }, form({
    fields: [dateField(), { name: 'descr', label: 'Description', max: 50 }], more: [h('h2', {}, 'Lines'), lines.node], button: 'Post', cancel: () => history.back(),
    save: async (v) => { const made = await post('/entries', { ...v, lines: lines.read() }); say(`Entry ${made.id} was posted.`); go(`#/entries/${made.id}`); },
  })));
};
pages['entries/one'] = async ([id]) => {
  const e = await get(`/entries/${id}`);
  const other = (n) => h('a', { href: `#/entries/${n}` }, String(n));
  show(`Journal entry ${id}`, [archiver('/entries', 'entries', e, `Entry ${id}`), can('entries.reverse') && e.source === 'MANUAL' && !e.reversedby && !e.reverses && act('Reverse', () => dialog(`Reverse entry ${id}`, {
    about: 'This posts its opposite. A posted entry can\'t be changed or removed.', fields: [dateField()], button: 'Reverse',
    save: async (v) => { const made = await post(`/entries/${id}/reverse`, v); say(`Entry ${made.id} reverses entry ${id}.`); go(`#/entries/${made.id}`); },
  }))],
  archivedNote(e), facts(['Date', e.date], ['Description', e.descr], ['Posted by', e.postedby], e.reverses && ['Reverses', other(e.reverses)], e.reversedby && ['Reversed by', other(e.reversedby)]),
  table(e.lines, [['Account', 'acctno', 'id'], ['Name', 'name', 'wide'], ['Debit', (l) => (l.amount > 0 ? l.amount : isHidden(l.amount) ? undefined : ''), 'money'], ['Credit', (l) => (l.amount < 0 ? -l.amount : isHidden(l.amount) ? undefined : ''), 'money']], {
    link: (l) => `#/entries?account=${l.acctno}`, foot: !isHidden(e.total) && h('tr', {}, h('td', { colspan: 2 }, 'Total'), h('td', { class: 'num' }, money(e.total)), h('td', { class: 'num' }, money(e.total))),
  }));
};
pages.balances = async (_, query) => {
  const day = query.date || me.today;
  const rows = await get('/balances', { date: day });
  const side = (sign) => rows.reduce((sum, r) => sum + Math.max(0, sign * r.balance), 0);
  show('Trial balance', null,
    h('div', { class: 'tools' }, h('label', {}, 'At the end of', h('input', { type: 'date', value: day, onchange: (e) => { if (e.target.value) go(`#/balances?date=${e.target.value}`); } }))),
    table(rows, [['Account', 'acctno', 'id'], ['Name', 'name', 'wide'], ['Type', (r) => ACCOUNT_TYPES[r.type]], ['Debit', (r) => (r.balance > 0 ? r.balance : ''), 'money'], ['Credit', (r) => (r.balance < 0 ? -r.balance : ''), 'money']], {
      link: (r) => `#/entries?account=${r.acctno}`, empty: 'Nothing was posted by then.', foot: h('tr', {}, h('td', { colspan: 3 }, 'Total'), h('td', { class: 'num' }, money(side(1))), h('td', { class: 'num' }, money(side(-1)))),
    }));
};

// Users
listPage('users', {
  title: 'Users', archived: false, add: ['Add a user', '#/users/new', 'admin'],
  columns: [['User name', 'username'], ['Name', 'name', 'wide'], ['Roles', 'rolenames', 'wide'], ['IBM i user', 'ibmiuser'], ['Web password', (r) => (r.web === 'Y' ? 'Set' : 'Not set')], ['Active', active]],
});
recordPage('users', {
  what: 'a user', fields: async () => [{ name: 'username', label: 'User name', max: 30 }, { name: 'name', label: 'Name', max: 40 },
    { name: 'ibmiuser', label: 'IBM i user', max: 10, hint: 'Lets them use the 5250 screens' }, ACTIVE_FIELD,
    { name: 'roles', label: 'Roles', type: 'ticks', hint: 'What they allow adds up.', options: (await get('/roles')).filter((r) => r.active === 'Y').map((r) => ({ value: r.id, label: r.name, about: r.about })) }],
  extra: async (u) => ({
    before: !me.company.main && h('p', { class: 'note' }, 'Only the roles can be changed here, and they count only in this company. The rest is changed in the main company.'),
    buttons: me.company.main && u.active === 'Y' && act('Make a web password code', async () => {
      try {
        const { code } = await post(`/users/${u.id}/code`);
        const box = dialog(`Code for ${u.username}`, {
          about: 'Give this to them. With it they set their own web password on the sign-in page. It works once, within a day, and isn\'t shown again.', fields: [],
          more: [h('p', { class: 'secret' }, code)], button: 'Done', save: async () => {},
        });
        box.querySelector('.buttons button[type=button]').remove();
      } catch (error) { oops(error); }
    }),
  }),
});

// Roles
listPage('roles', {
  title: 'Roles', archived: false, add: ['Add a role', '#/roles/new', 'admin'],
  columns: [['Role', 'name'], ['What it is for', 'about', 'wide'], ['Active', active]],
});
recordPage('roles', {
  what: 'a role', may: (r) => r.isadmin !== 'Y', fields: async () => [
    { name: 'name', label: 'Role', max: 30 }, { name: 'about', label: 'What it is for', max: 60 }, ACTIVE_FIELD,
    { name: 'rights', label: 'What it allows', type: 'ticks', hint: 'What a right needs is added when you save. Without the amounts at the end, those are left out of everything.',
      options: (await get('/rights')).map((r) => ({ value: r.code, label: r.name, group: r.area })) }],
  extra: async (r) => ({ before: r.isadmin === 'Y' && h('p', { class: 'note' }, 'The administrator role always has every right, and can\'t be changed.') }),
});

// Company settings
pages.settings = async () => {
  const s = await get('/settings');
  const fields = [
    { name: 'name', label: 'Company name', max: 40 }, { name: 'address', label: 'Address', max: 40 }, { name: 'city', label: 'City', max: 30 },
    { name: 'region', label: 'State', max: 20 }, { name: 'postcode', label: 'Postal code', max: 12 }, { name: 'phone', label: 'Phone', max: 20 },
    { name: 'email', label: 'Email', max: 60 }, { name: 'taxno', label: 'Tax number', max: 20 },
    { name: 'invdays', label: 'Invoices are due in, days', type: 'number' }, { name: 'taxrate', label: 'Tax rate for new customers, %', type: 'number' },
    { name: 'creditlim', label: 'Credit limit for new customers', type: 'number' }, { name: 'terms', label: 'Days to pay new vendors', type: 'number' }];
  const about = facts(['Library', s.library], s.changedby && ['Last changed', `${s.changed.slice(0, 10)} by ${s.changedby}`]);
  if (!can('settings.change')) {
    show('Company settings', null, about, facts(...fields.map((f) => [f.label, String(s[f.name])])),
      h('h2', {}, 'Accounts Keel posts to'), table(s.accounts, [['For', 'name', 'wide'], ['Account', 'acctno', 'id'], ['Name', 'acctname', 'wide']]));
    return;
  }
  const inputs = s.accounts.map((a) => pick('account', { id: a.acctno, text: String(a.acctno) }, { label: a.name, onpick: (row) => { inputs[s.accounts.indexOf(a)].about.textContent = row.name; } }));
  const rows = s.accounts.map((a, i) => {
    inputs[i].about = h('td', { class: 'wide muted' }, a.acctname);
    return h('tr', { 'data-used': '' }, h('td', { class: 'wide' }, a.name), h('td', { class: 'what' }, inputs[i]), inputs[i].about);
  });
  show('Company settings', null, about, h('div', { class: 'card' }, form({
    fields, values: s,
    more: [h('h2', {}, 'Accounts Keel posts to'), h('div', { class: 'scroll' }, h('table', { class: 'edit' }, h('thead', {}, h('tr', {}, h('th', {}, 'For'), h('th', {}, 'Account'), h('th', {}, 'Name'))), h('tbody', {}, rows)))],
    save: async (values) => {
      for (const f of fields) if (f.type === 'number' && values[f.name] === '') values[f.name] = 0;
      await put('/settings', { ...values, accounts: s.accounts.map((a, i) => ({ code: a.code, acctno: inputs[i].input.value.trim() })), changed: s.changed });
      me = await get('/session');
      say('The settings were saved.');
      render();
    },
  })));
};

// The button to make a token of your own, for any company you may go into
const tokenMaker = (main) => can('tokens.make') && act('Make a token', () => dialog('Make a token', {
  about: `A program that has it can do whatever you can${me.companies.length > 1 ? ' in that company, and in no other' : ' in Keel'}, for 180 days.`,
  fields: [{ name: 'name', label: 'What it is for', max: 40 },
    ...(me.companies.length > 1 ? [{ name: 'company', label: 'Company', type: 'choice', options: Object.fromEntries(me.companies.map((c) => [c.id, c.name])), value: String(me.company.id) }] : [])],
  button: 'Make it',
  save: async (v) => {
    const { token } = await post('/tokens', v);
    const company = me.companies.length > 1 && me.companies.find((c) => String(c.id) === v.company).name;
    await render();
    root.querySelector('main').append(h('div', { class: 'card' }, h('h2', {}, `Token for ${v.name}${company ? `, in ${company}` : ''}`), h('p', {}, 'Copy it now. It isn\'t shown again.'), h('p', { class: 'secret' }, token)));
  },
}), main);

// Your account
pages.account = async () => {
  const tokens = await get('/tokens');
  show(me.name, null,
    facts(['User name', me.username], [me.companies.length > 1 ? 'Roles in this company' : 'Roles', me.roles.join(', ') || 'None yet']),
    h('p', { class: 'muted' }, 'To change your web password, ask an administrator for a code, then use it on the sign-in page.'),
    h('div', { class: 'head' }, h('h2', {}, 'Tokens for programs'), tokenMaker()),
    table(tokens, [['For', 'name', 'wide'], ...(me.companies.length > 1 ? [['Company', 'company', 'wide']] : []), ['Made', 'created'], ['Works until', 'expires'], ['', (t) => h('button', {
      onclick: async () => { try { await call('DELETE', `/tokens/${t.id}`); say(`The token for ${t.name} no longer works.`); render(); } catch (error) { oops(error); } },
    }, 'Take back')]], { empty: 'You have none.' }),
    h('p', { class: 'muted' }, 'What programs can do is described at ', h('a', { href: '/api/openapi.json' }, '/api/openapi.json'), `. AI tools connect to ${location.origin}/mcp, with a token.`));
};

// Everyone's tokens
pages['all-tokens'] = async () => {
  const tokens = await get('/tokens/all');
  show('Tokens for programs', tokenMaker(true),
    h('p', { class: 'muted' }, `Who has let a program or AI tool into ${me.company.main ? 'Keel' : 'this company'}. Each can do what its user can. A token you make here is your own.`),
    table(tokens, [['User', 'username'], ['For', 'name', 'wide'], ['Company', 'company', 'wide'], ['Made', 'created'], ['Works until', 'expires'],
      ['', (t) => act('Take back', () => ask(`Take back ${t.username}'s token?`, `${t.name}: it stops working at once, and can't be brought back.`, 'Take it back', `/tokens/${t.id}/end`,
        () => { say(`${t.username}'s token for ${t.name} no longer works.`); render(); }))]], { empty: 'Nobody has a token.' }));
};

// ---- Signing in and out -----------------------------------------

function signInPage(note = '', withCode = false) {
  document.title = 'Keel';
  const passwordField = { name: 'password', label: withCode ? 'New password' : 'Password', type: 'password', max: 200, autocomplete: withCode ? 'new-password' : 'current-password', hint: withCode ? 'At least 10 characters' : undefined };
  root.replaceChildren(h('div', { class: 'signin' }, h('div', { class: 'card' },
    h('div', { class: 'brand' }, h('img', { src: '/keel.svg', alt: '' }), 'Keel'),
    note && h('p', { class: 'note good' }, note),
    form({
      fields: [{ name: 'username', label: 'User name', max: 30, autocomplete: 'username' }, withCode && { name: 'code', label: 'Code', max: 20, hint: 'From a Keel administrator' }, passwordField,
        withCode && { ...passwordField, name: 'again', label: 'New password again', hint: undefined }].filter(Boolean),
      button: withCode ? 'Set password' : 'Sign in',
      save: async ({ again, ...values }) => {
        if (withCode && again !== values.password) throw new ApiError(422, { message: 'The two passwords differ.', field: 'again' });
        await post(withCode ? '/password' : '/session', values);
        me = await get('/session');
        render();
      },
    }),
    h('p', {}, h('a', { href: '#', onclick: (e) => { e.preventDefault(); signInPage('', !withCode); } }, withCode ? 'I have a password' : 'I have a code to set my password')))));
  root.querySelector('input').focus();
}

async function signOut(e) {
  e.preventDefault();
  await call('DELETE', '/session').catch(() => {});
  me = null;
  history.replaceState(null, '', '#/home');
  signInPage();
}

// ---- Finding the page -------------------------------------------

function oops(error) {
  if (!me) return;
  if (!(error instanceof ApiError)) console.error(error);
  say(error instanceof ApiError ? error.message : 'Something went wrong on this page.', 'bad');
  show('Keel', null, link('Back to the first page', '#/home'));
}

let renders = 0;
async function render() {
  if (!me) return;
  const mine = ++renders;
  for (const box of document.querySelectorAll('dialog')) box.close();
  pageGone.abort();
  pageGone = new AbortController();
  const [where, search] = location.hash.replace(/^#\/?/, '').split('?');
  const [name = 'home', id, more] = where.split('/');
  const page = pages[id === undefined ? name || 'home' : id === 'new' ? `${name}/new` : `${name}/${more || 'one'}`];
  try {
    if (!page) throw new ApiError(404, { message: 'There is no such page.' });
    await page([id], Object.fromEntries(new URLSearchParams(search)));
    if (mine === renders) scrollTo(0, 0);
  } catch (error) {
    if (mine === renders) oops(error);
  }
}

addEventListener('hashchange', render);
try {
  me = await get('/session');
  render();
} catch (error) {
  signInPage(error.status === 401 ? '' : error.message);
}
