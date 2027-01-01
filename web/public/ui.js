// What every page of Keel is made with: calls to the API, tables, forms,
// and boxes to choose from a list.

export let me = null;       // who is signed in, and what they may do
export const setMe = (someone) => { me = someone; };
export const root = document.getElementById('app');
// Ends with the page that is on screen
export const page = { gone: new AbortController(), signedOut: () => {} };

// ---- Small tools ------------------------------------------------

// h('td', { class: 'num' }, 'text', node): text is never read as HTML
// A link to a page this person may not see is only its text
export function h(tag, attrs = {}, ...children) {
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

// Drawings: svg('path', { d: '...' })
export function svg(tag, attrs = {}, ...children) {
  const node = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [name, value] of Object.entries(attrs)) node.setAttribute(name, value);
  node.append(...children.flat());
  return node;
}
const DRAWINGS = {
  grid: 'M4 4h4v4H4zM10 4h4v4h-4zM16 4h4v4h-4zM4 10h4v4H4zM10 10h4v4h-4zM16 10h4v4h-4zM4 16h4v4H4zM10 16h4v4h-4zM16 16h4v4h-4z',
  dashboard: 'M4 13a8 8 0 0 1 16 0M12 13l4-4M4 17h16', sales: 'M4 18l5-6 4 3 7-9M15 6h5v5', purchasing: 'M3 4h3l2 11h10l2-8H7M9 19.5h.01M17 19.5h.01',
  inventory: 'M4 8l8-4 8 4v8l-8 4-8-4zM4 8l8 4 8-4M12 12v8', manufacturing: 'M4 20V9l5 4V9l5 4V5h6v15zM8 17h2M14 17h2',
  accounting: 'M5 4h14v16H5zM8 8h8M8 12h2M14 12h2M8 16h2M14 16h2', settings: 'M4 7h9M17 7h3M4 17h3M11 17h9M13 5v4M9 15v4M4 12h16',
  search: 'M10.5 17a6.5 6.5 0 1 0 0-13 6.5 6.5 0 0 0 0 13zM15.5 15.5L20 20', down: 'M6 9l6 6 6-6', left: 'M15 6l-6 6 6 6', right: 'M9 6l6 6-6 6',
  filter: 'M4 5h16l-6 8v6l-4-2v-4z', group: 'M4 6h10M8 12h12M8 18h12', star: 'M12 4l2.5 5.2 5.7.8-4.1 4 1 5.7-5.1-2.7-5.1 2.7 1-5.7-4.1-4 5.7-.8z',
  bell: 'M6 16v-5a6 6 0 0 1 12 0v5l2 2H4zM10 21h4',
  gear: 'M12 6h.01M12 12h.01M12 18h.01', close: 'M7 7l10 10M17 7L7 17', check: 'M5 12l5 5 9-11', user: 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM5 20a7 7 0 0 1 14 0',
};
export const icon = (name) => svg('svg', { viewBox: '0 0 24 24', class: `icon ${name}`, 'aria-hidden': 'true' }, svg('path', { d: DRAWINGS[name] }));

// A button with a menu under it. Fill gives what is in it each time it opens
export function dropdown(label, fill, { name, cls = '', wide } = {}) {
  const box = h('div', { class: `menu ${wide ? 'wide' : ''}`, hidden: true });
  const button = h('button', { type: 'button', 'aria-expanded': 'false', 'aria-haspopup': 'true', 'aria-label': name, title: name, onclick: () => (box.hidden ? open() : close()) }, label);
  const wrap = h('div', { class: `dropdown ${cls}`, onkeydown: (e) => {
    if (e.key === 'Escape' && !box.hidden) { e.stopPropagation(); close(); button.focus(); }
    if (box.hidden || !['ArrowDown', 'ArrowUp'].includes(e.key) || e.target.matches('input, select')) return;
    e.preventDefault();
    const all = [...box.querySelectorAll('a, button')];
    const at = all.indexOf(document.activeElement);
    all[(at + (e.key === 'ArrowDown' ? 1 : all.length - 1) + (at < 0 && e.key === 'ArrowUp' ? 1 : 0)) % all.length]?.focus();
  } }, button, box);
  const outside = (e) => { if (!wrap.contains(e.target)) close(); };
  function open() {
    box.replaceChildren(...[fill(close)].flat(3).filter(Boolean));
    box.hidden = false;
    button.setAttribute('aria-expanded', 'true');
    // Keep it on the screen
    box.classList.toggle('end', wrap.getBoundingClientRect().left + box.offsetWidth > innerWidth - 8);
    document.addEventListener('pointerdown', outside, true);
    document.addEventListener('focusin', outside);
  }
  function close() {
    box.hidden = true;
    button.setAttribute('aria-expanded', 'false');
    document.removeEventListener('pointerdown', outside, true);
    document.removeEventListener('focusin', outside);
  }
  box.addEventListener('click', (e) => { if (e.target.closest('a, [data-closes]')) close(); });
  wrap.close = close;
  // Fill it again while it is open, and stay where the keyboard was
  wrap.refresh = () => {
    if (box.hidden) return;
    const all = () => [...box.querySelectorAll('a, button, input, summary')];
    const at = all().indexOf(document.activeElement);
    box.replaceChildren(...[fill(close)].flat(3).filter(Boolean));
    if (at >= 0) all()[at]?.focus();
  };
  return wrap;
}

export class ApiError extends Error {
  constructor(status, { message, field }) {
    super(message || 'Keel could not be reached.');
    this.status = status;
    this.field = field || '';
  }
}

export async function call(method, path, body) {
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
    page.signedOut();
  }
  throw new ApiError(res.status, out);
}
export const get = (path, query = {}) => {
  const used = Object.entries(query).filter(([, v]) => v);
  return call('GET', path + (used.length ? `?${new URLSearchParams(used)}` : ''));
};
export const post = (path, body) => call('POST', path, body);
export const put = (path, body) => call('PUT', path, body);

const fixed = (least, most) => new Intl.NumberFormat('en-US', { minimumFractionDigits: least, maximumFractionDigits: most });
export const FORMATS = { money: fixed(2, 2), qty: fixed(0, 3), cost: fixed(2, 4), parts: fixed(0, 4) };
// Amounts someone may not see aren't sent. They are undefined here
export const isHidden = (n) => n === undefined || Number.isNaN(n);
export const money = (n) => (isHidden(n) ? undefined : FORMATS.money.format(n));
export const cost = (n) => (isHidden(n) ? undefined : FORMATS.cost.format(n));
export const qty = (n) => FORMATS.qty.format(n);
// All of these rights, with a space between
export const can = (rights) => !rights || rights.split(' ').every((right) => me && me.rights.includes(right));
// What it takes to open each page. The API checks it again
export const SEES = {
  customers: 'customers.see', orders: 'orders.see', shipments: 'shipments.see', invoices: 'invoices.see', receivables: 'invoices.see money.credit',
  vendors: 'vendors.see', 'purchase-orders': 'pos.see', receipts: 'receipts.see', bills: 'bills.see', payables: 'bills.see money.cost',
  items: 'items.see', units: 'items.see', movements: 'items.see', 'work-orders': 'work.see', accounts: 'accounts.see', entries: 'entries.see', balances: 'accounts.see money.books',
  users: 'admin', roles: 'admin', 'all-tokens': 'admin', settings: 'settings.see',
};
export const mayOpen = (to) => !to.startsWith('#/') || can(SEES[to.split(/[/?]/)[1]]);

export const tag = (text, tone = '') => h('span', { class: `tag ${tone}` }, text);

// ---- Tables -----------------------------------------------------

// A column is [heading, name of a value or a function of the row, format]
function cell(row, [, value, format]) {
  const v = typeof value === 'function' ? value(row) : row[value];
  if (FORMATS[format] && typeof v === 'number') return h('td', { class: 'num' }, FORMATS[format].format(v));
  if (format === 'id') return h('td', {}, String(v));
  return h('td', { class: format === 'wide' ? 'wide' : undefined }, v === null || v === undefined ? '' : v);
}

export function table(rows, columns, { link, foot, empty = 'Nothing here yet.' } = {}) {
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

export const facts = (...list) => h('div', { class: 'card' }, h('dl', {}, list.filter((one) => one && one[1] !== undefined).map(([name, value]) =>
  h('div', {}, h('dt', {}, name), h('dd', {}, value === '' || value === null ? '–' : value)))));

export const totalRow = (columns, label, value) => !isHidden(value) && h('tr', {}, h('td', { colspan: columns - 1 }, label), h('td', { class: 'num' }, money(value)));

// ---- Forms ------------------------------------------------------

// Fields are { name, label, type, max, options, hint, value }
export function field(f, value) {
  let input;
  if (f.type === 'choice') {
    input = h('select', { name: f.name }, Object.entries(f.options).map(([v, text]) => h('option', { value: v, selected: v === value }, text)));
  } else if (f.type === 'pick') {
    const picker = pick(f.from, value || null, { name: f.name, onpick: f.onpick });
    input = picker;
  } else if (f.type === 'unit') {
    input = unitSelect(value, { name: f.name, blank: f.blank, waits: f.waits, itemid: f.itemid });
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

export function showProblem(form, error) {
  for (const bad of form.querySelectorAll('[aria-invalid]')) bad.removeAttribute('aria-invalid');
  for (const bad of form.querySelectorAll('tr.bad')) bad.classList.remove('bad');
  const note = form.querySelector('.problem');
  note.replaceChildren(error ? h('p', { class: 'note bad', role: 'alert' }, error.message) : '');
  if (!error || !error.field) return;
  const line = /^line(\d+)$/.exec(error.field);
  const row = line && [...form.querySelectorAll('tr[data-used]')][line[1] - 1];
  const input = row ? row.querySelector('input, select') : form.querySelector(`[name="${CSS.escape(error.field)}"]`);
  if (row) row.classList.add('bad');
  if (input) {
    // It may be on a tab that isn't showing
    input.closest('[role=tabpanel]')?.open();
    if (!row) input.setAttribute('aria-invalid', 'true');
    input.focus();
  }
}

// A form that runs save and shows what is wrong. More is what goes
// between the fields and the buttons
export function form({ fields, values = {}, more = [], button = 'Save', cancel, save, outside, before }) {
  // Outside is a button that is somewhere else on the page
  const go = outside || h('button', { class: 'main' }, button);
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
  before,
  fields.length > 0 && h('div', { class: 'fields' }, fields.map((f) => field(f, values[f.name] ?? f.value))),
  more,
  !outside && h('div', { class: 'buttons' }, go, cancel && h('button', { type: 'button', onclick: cancel }, 'Cancel')));
  return node;
}

export function dialog(title, options) {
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

export function pick(from, chosen, { name, onpick = () => {}, label } = {}) {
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
    input.dispatchEvent(new Event('change', { bubbles: true }));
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
  addEventListener('scroll', close, { passive: true, capture: true, signal: page.gone.signal });
  // The input carries the choice. The list is beside it
  const wrap = h('div', { class: 'pick' }, input, list);
  wrap.input = input;
  return wrap;
}

// The units items can be counted in, by item id: [{ unit, name, stockqty,
// num, den, stockunit }], its own first
export async function unitsOf(ids) {
  const all = [...new Set(ids)];
  const out = new Map(all.map((id) => [id, []]));
  for (let i = 0; i < all.length; i += 40) for (const row of await get('/units/usable', { items: all.slice(i, i + 40).join(',') })) out.get(row.itemid).push(row);
  return out;
}
export const unitText = (u) => (u.how === 'S' ? u.unit : `${u.unit} (${Number(u.stockqty.toFixed(4)) || u.stockqty} ${u.stockunit})`);

// A dropdown of units: those of one item, its own first, or all there are.
// Blank is the text for none. Waits is for when the item isn't known yet
export function unitSelect(value, { name, label, blank, waits, itemid, except, onpick } = {}) {
  const option = (code, text) => h('option', { value: code }, text);
  let units = [];
  let turn = 0;
  const node = h('select', { name, 'aria-label': label, onchange: () => onpick?.(units.find((u) => u.code === node.value)) });
  const fill = (wanted) => {
    const has = !wanted || units.some((u) => u.code === wanted);
    node.replaceChildren(...[blank !== undefined && option('', blank), !has && option(wanted, wanted), ...units.map((u) => option(u.code, u.text))].filter(Boolean));
    node.value = wanted || (blank !== undefined ? '' : units[0]?.code ?? '');
  };
  // For another item, or for none yet
  node.offer = async (id, wanted = '') => {
    const mine = (turn += 1);
    units = [];
    fill(wanted);
    if (!id && waits) return;
    let found;
    try {
      found = id ? (await unitsOf([id])).get(id).map((u) => ({ code: u.unit, name: u.name, text: u.how === 'S' ? `${u.unit} – ${u.name}` : `${unitText(u)} – ${u.name}` }))
        : (await get('/units')).filter((u) => u.code !== except).map((u) => ({ code: u.code, name: u.name, text: `${u.code} – ${u.name}` }));
    } catch { return; }
    if (mine !== turn) return;
    units = found;
    // It may have been chosen or cleared while the list was on its way
    fill(node.value);
  };
  node.offer(itemid, value);
  return node;
}

// Lines of an order, entry or parts list. Columns are
// { name, label, from (a picker), unit (any unit) or number, fill(row, set) }, or for the
// unit of the item { name, label, units: what it is at first(row), price:
// the column that goes along with it, places: its decimals }
export function lineEditor(columns, rows, { total, least = 3 } = {}) {
  const body = h('tbody');
  const sum = h('td', { class: 'num' });
  const read = () => [...body.children].map((tr) => {
    const values = Object.fromEntries(columns.map((c) => [c.name, tr.inputs[c.name].value.trim()]));
    // A unit alone is nothing yet
    const used = columns.some((c) => !c.units && values[c.name] !== '');
    if (used) tr.dataset.used = ''; else delete tr.dataset.used;
    return used ? values : null;
  }).filter(Boolean);
  const change = () => { if (total) sum.textContent = total(read()); };

  const unitColumn = columns.find((c) => c.units);
  // What one of a unit costs, from what one of another did. Own is the
  // item's usual price, for when it still is that
  const priceIn = (price, was, now, own) => {
    // Halves go up, as on IBM i, also when they come out a hair under
    const round = (n) => Number((n * (1 + 1e-12)).toFixed(unitColumn.places));
    const at = (u) => own * u.num / u.den;
    return String(own !== undefined && round(at(was)) === Number(price) ? round(at(now)) : round(price * was.den / was.num * now.num / now.den));
  };

  function add(values = {}) {
    const inputs = {};
    let usable = [];
    let unit = null;
    let own;
    let turn = 0;
    // Show the units of an item. Wanted is the one to start with
    const offer = (list, wanted) => {
      usable = list;
      unit = list.find((u) => u.unit === wanted) || list[0];
      inputs[unitColumn.name].replaceChildren(...list.map((u) => h('option', { value: u.unit, selected: u === unit }, unitText(u))));
      inputs[unitColumn.name].value = unit.unit;
    };
    const picked = async (row) => {
      if (!unitColumn) return;
      const mine = (turn += 1);
      const before = unit;
      let list;
      try { list = (await unitsOf([row.id])).get(row.id); } catch { return; }
      if (mine !== turn || !list.length) return;
      offer(list, unitColumn.units(row));
      own = row[unitColumn.price];
      const input = inputs[unitColumn.price];
      // The price just filled in is for the item's own unit
      if (input && !before && own !== undefined && Number(input.value) === own) { input.value = priceIn(own, list[0], unit, own); change(); }
    };
    const about = h('td', { class: 'wide muted' }, values.name || '');
    const set = (name, value) => { if (!inputs[name].value) inputs[name].value = value; };
    const cells = columns.map((c) => {
      if (c.unit) {
        inputs[c.name] = unitSelect(values[c.name], { label: c.label, blank: '', except: c.except, onpick: (u) => { about.textContent = u ? u.name : ''; if (u) c.fill?.(u, set); change(); } });
        return h('td', { class: 'what' }, inputs[c.name]);
      }
      if (c.from) {
        const picker = pick(c.from, values[c.name] ? { id: values[c.name], text: String(values[c.name]) } : null, {
          label: c.label, onpick: (row) => { about.textContent = row.name; c.fill?.(row, set); change(); picked(row); },
        });
        inputs[c.name] = picker.input;
        // Until it is known which item it is, its units aren't either
        picker.input.addEventListener('input', () => {
          about.textContent = '';
          if (!unitColumn) return;
          turn += 1;
          usable = [];
          unit = null;
          inputs[unitColumn.name].replaceChildren();
        });
        return h('td', { class: 'what' }, picker);
      }
      if (c.units) {
        inputs[c.name] = h('select', { 'aria-label': c.label, onchange: () => {
          const now = usable.find((u) => u.unit === inputs[c.name].value);
          const input = inputs[c.price];
          if (input && unit && now && Number(input.value) > 0) input.value = priceIn(Number(input.value), unit, now, own);
          unit = now;
          change();
        } }, values[c.name] && h('option', { value: values[c.name] }, values[c.name]));
        return h('td', { class: 'unit' }, inputs[c.name]);
      }
      inputs[c.name] = h('input', { inputmode: 'decimal', value: values[c.name] ?? '', 'aria-label': c.label, oninput: change });
      return h('td', { class: 'num' }, inputs[c.name]);
    });
    cells.splice(1, 0, about);
    const tr = h('tr', {}, cells, h('td', {}, h('button', {
      type: 'button', class: 'plain', 'aria-label': 'Remove line', title: 'Remove line', onclick: () => { tr.remove(); change(); body.dispatchEvent(new Event('change', { bubbles: true })); },
    }, '✕')));
    tr.inputs = inputs;
    tr.offer = offer;
    body.append(tr);
  }
  rows.forEach((row) => add(row));
  if (unitColumn && rows.length) {
    const mine = [...body.children];
    unitsOf(rows.map((row) => row.itemid)).then((all) => mine.forEach((tr, i) => {
      const list = all.get(rows[i].itemid);
      const now = tr.inputs[unitColumn.name].value;
      // Not if it was changed meanwhile, or can't be had in it any more
      if (now === rows[i][unitColumn.name] && list.some((u) => u.unit === now)) tr.offer(list, now);
    })).catch(() => {});
  }
  while (body.children.length < Math.max(least, rows.length)) add();
  change();
  const heads = [columns[0].label, 'Name', ...columns.slice(1).map((c) => c.label)];
  const node = h('div', {},
    h('div', { class: 'scroll' }, h('table', { class: 'edit' },
      h('thead', {}, h('tr', {}, heads.map((name, i) => h('th', { class: i > 1 && !columns[i - 1].units ? 'num' : undefined }, name)), h('th'))),
      body, total && h('tfoot', {}, h('tr', {}, h('td', { colspan: columns.length }, 'Total'), sum, h('td'))))),
    h('button', { type: 'button', onclick: () => { add(); body.lastChild.querySelector('input, select').focus(); } }, 'Add a line'));
  return { node, read };
}
