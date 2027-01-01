// Keel's web page. Everything it shows and does goes through the REST
// API at /api, so it can do nothing that the API doesn't allow.
// Lists are described in views.js and drawn by list.js. Here are the forms.

import { me, setMe, root, page, h, tag, get, post, put, call, can, mayOpen, money, cost, qty, isHidden, table, totalRow, form, dialog, pick, lineEditor, unitText, ApiError } from './ui.js';
import { VIEWS, ORDER, PO, WORK, ACCOUNT_TYPES, ITEM_TYPES, MOVES, UNIT_KINDS, YES_NO } from './views.js';
import { show, sheet, stat, figure, say, go, link, act, ask, oops, appsPage, dirty, mayLeave } from './shell.js';
import { listPage, subList, subTable } from './list.js';

const render = () => page.render();
const pages = { home: appsPage };
for (const name of Object.keys(VIEWS)) pages[name] = () => listPage(name);

// ---- What the forms share ---------------------------------------

const to = (where, text) => h('a', { href: `#/${where}` }, String(text));
// Only those of one customer, vendor, etc. The name is for the search box
const only = (field, id, name) => `${field}=${id}~${encodeURIComponent(name)}`;
const lastChanged = (r) => r.changedby && `Last changed ${r.changed.slice(0, 10)} by ${r.changedby}`;
const late = (day, isLate) => (isLate ? h('span', { class: 'late' }, `${day} late`) : day);
const archived = (record) => record.active === 'N' && ['Archived'];
const dateField = (label = 'Date', more = {}) => ({ name: 'date', label, type: 'date', value: me.today, ...more });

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

// Pages for one record whose fields can be changed. Fields may be a function
// that gets them. A field with needs is only for those with that right
function recordPage(name, { kind, what = kind.toLowerCase(), path = `/${name}`, fields, extra, right, id = 'id', title = (r) => r.name, may = () => can(right ? `${right}.change` : 'admin') }) {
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
    if (f.type !== 'ticks') return f.options ? f.options[value] : String(value ?? '');
    return f.options.filter((o) => value.includes(o.value)).map((o) => o.label).join(', ');
  };
  pages[`${name}/new`] = async () => {
    const list = await mine();
    sheet('New', { kind, heading: `New ${what}`, edit: { isNew: true, fields: list.map((f) => ({ ...f, readonly: false })), save: save(list, null) } });
  };
  pages[`${name}/one`] = async ([key]) => {
    const [record, all] = await Promise.all([get(`${path}/${key}`), mine()]);
    // Only the units this item can be had in
    const list = all.map((f) => (f.ofItem ? { ...f, itemid: record.id } : f));
    const more = extra ? await extra(record) : {};
    const known = list.map((f) => [f.label, told(f, record[f.name])]);
    sheet(title(record), {
      kind, menu: [right && archiver(path, right, record, title(record), record[id]), more.menu], actions: more.actions, stats: more.stats, note: more.note, tabs: more.tabs, ribbon: right && archived(record), foot: lastChanged(record),
      ...(may(record) ? { edit: { fields: list, values: record, save: save(list, record) } } : { groups: [known.slice(0, Math.ceil(known.length / 2)), known.slice(Math.ceil(known.length / 2))] }),
    });
  };
}

pages.dashboard = async () => {
  const s = await get('/summary');
  // Only what this person may see was sent
  const tile = (value, text, where, more) => value !== undefined
    && h('a', { class: 'tile', href: `#/${where}` }, h('b', {}, value), text, more && h('div', {}, h('small', { class: 'late' }, more)));
  const tiles = (title, list) => list.some(Boolean) && [h('h2', {}, title), h('div', { class: 'tiles' }, list)];
  const work = tiles('To do', [
    tile(s.ordersopen, 'sales orders to ship', 'orders?f=open', s.ordersheld ? `${s.ordersheld} more on credit hold` : ''),
    tile(s.toinvoice, 'shipments to invoice', 'shipments?f=todo'),
    tile(s.posopen, 'purchase orders to come', 'purchase-orders?f=open'),
    tile(s.tobill, 'receipts without a bill', 'receipts?f=todo'),
    tile(s.workopen, 'work orders unfinished', 'work-orders?f=todo'),
    tile(s.lowstock, 'items to reorder', 'items?f=low')]);
  const sums = tiles('Money', [
    tile(money(s.cash), 'cash', 'balances'),
    tile(money(s.owedtous), 'owed to us', 'receivables', s.owedtouslate ? `${money(s.owedtouslate)} late` : ''),
    tile(money(s.weowe), 'we owe', 'payables', s.weowelate ? `${money(s.weowelate)} late` : ''),
    tile(money(s.stockvalue), 'in stock', 'items')]);
  show('At a glance', null, work, sums, !work && !sums && h('p', {}, 'You have no roles that show anything yet. Ask a Keel administrator.'));
};

// ---- Customers, vendors and items -------------------------------

const CONTACT = [
  { name: 'name', label: 'Name', max: 40 }, { name: 'contact', label: 'Contact', max: 40 },
  { name: 'phone', label: 'Phone', max: 20 }, { name: 'email', label: 'Email', max: 60 },
  { name: 'address', label: 'Address', max: 40 }, { name: 'city', label: 'City', max: 30 },
  { name: 'region', label: 'State', max: 20 }, { name: 'postcode', label: 'Postal code', max: 12 },
];
const ACTIVE_FIELD = { name: 'active', label: 'Active', type: 'choice', options: YES_NO, value: 'Y' };

recordPage('customers', {
  kind: 'Customer', right: 'customers', fields: () => [...CONTACT,
    { name: 'creditlim', label: 'Credit limit', type: 'number', needs: 'money.credit', value: me.company.creditlim, hint: '0 means no credit' },
    { name: 'taxrate', label: 'Tax rate, %', type: 'number', value: me.company.taxrate }],
  extra: (r) => {
    const his = [[['custid', 'is', r.id]]];
    const mine = only('custid', r.id, r.name);
    return { stats: [stat('Sales orders', 'orders', his, mine), stat('Shipments', 'shipments', his, mine), stat('Invoices', 'invoices', his, mine),
      can('money.price') && stat('Still owed', 'invoices', [...his, [['unpaid', 'is', 'Y']]], `f=unpaid&${mine}`, 'owed')] };
  },
});
recordPage('vendors', {
  kind: 'Vendor', right: 'vendors', fields: () => [...CONTACT, { name: 'terms', label: 'Days to pay', type: 'number', value: me.company.terms, hint: 'From the date of the bill' }],
  extra: (r) => {
    const theirs = [[['vendid', 'is', r.id]]];
    const mine = only('vendid', r.id, r.name);
    return { stats: [stat('Purchase orders', 'purchase-orders', theirs, mine), stat('Receipts', 'receipts', theirs, mine), stat('Bills', 'bills', theirs, mine),
      can('money.cost') && stat('We owe', 'bills', [...theirs, [['unpaid', 'is', 'Y']]], `f=unpaid&${mine}`, 'owed')] };
  },
});

recordPage('items', {
  kind: 'Item', right: 'items', title: (r) => `${r.sku} ${r.name}`, fields: [
    { name: 'sku', label: 'Item', max: 20 }, { name: 'name', label: 'Name', max: 40 },
    { name: 'type', label: 'Type', type: 'choice', options: ITEM_TYPES, value: 'B' }, { name: 'unit', label: 'Kept in', type: 'unit', value: 'EA', hint: 'The unit of its stock, price and cost' },
    { name: 'sellunit', label: 'Sold in', type: 'unit', ofItem: true, blank: 'As it is kept', hint: 'For new orders' }, { name: 'buyunit', label: 'Bought in', type: 'unit', ofItem: true, blank: 'As it is kept', hint: 'For new purchase orders' },
    { name: 'price', label: 'Price', type: 'number', needs: 'money.price' }, { name: 'reorder', label: 'Reorder at', type: 'number', hint: 'Low when stock is at or under this' }],
  extra: async (item) => {
    const [units, moves, parts] = await Promise.all([get(`/items/${item.id}/units`), subList('movements', [[['itemid', 'is', item.id]]], { without: ['what', 'sku', 'name', 'itemid', 'unit'], empty: 'Nothing here yet.',
      columns: ['date', ['kind', { wide: true }], ['qty', { format: 'qty', sum: true }], ['value', { format: 'money', sum: true }], 'ref', 'movedby', ['entryid', { text: (r) => (r.entryid ? to(`entries/${r.entryid}`, r.entryid) : '') }]] }), item.type === 'M' ? get(`/items/${item.id}/parts`) : []]);
    const adjust = () => dialog('Adjust stock', {
      about: `There are ${qty(item.onhand)} ${item.unit} now. Type how many to add, or a number below 0 to take away.`,
      fields: [{ name: 'qty', label: 'Change', type: 'number' }, { name: 'unit', label: 'Unit', type: 'choice', value: item.unit, options: Object.fromEntries(units.usable.map((u) => [u.unit, unitText({ ...u, stockunit: item.unit })])) }, dateField(), { name: 'ref', label: 'Reason', max: 20 },
        can('money.cost') && { name: 'unitcost', label: 'Cost of each, when adding', type: 'number', hint: 'In that unit. Blank means the average' }].filter(Boolean),
      button: 'Adjust',
      save: async (v) => { await post(`/items/${item.id}/stock`, { ...v, kind: 'A' }); say('Stock was adjusted.'); render(); },
    });
    const editParts = () => {
      const lines = lineEditor([{ name: 'sku', label: 'Item', from: 'item' }, { name: 'qty', label: 'For one' }, { name: 'unit', label: 'Unit', units: (row) => row.unit }], parts);
      dialog(`What one ${item.sku} is made of`, {
        wide: true, fields: [], more: [lines.node], save: async () => { await put(`/items/${item.id}/parts`, { lines: lines.read() }); say('The parts list was saved.'); render(); },
      });
    };
    const editUnits = () => {
      const lines = lineEditor([{ name: 'unit', label: 'Unit', unit: true, except: item.unit, fill: (_, set) => set('unitqty', '1') }, { name: 'unitqty', label: 'This many' }, { name: 'stockqty', label: `is this many ${item.unit}` }], units.lines);
      dialog(`Units of ${item.sku}`, {
        about: `Say what is in a pack, such as 1 BOX is 12 ${item.unit}. Units of the same kind, such as feet and inches, convert by themselves. Orders already saved keep the conversion they had.`,
        wide: true, fields: [], more: [lines.node], save: async () => { await put(`/items/${item.id}/units`, { lines: lines.read() }); say('The units were saved.'); render(); },
      });
    };
    const its = [[['itemid', 'is', item.id]]];
    const mine = only('itemid', item.id, item.sku);
    return {
      actions: [can('items.stock') && act('Adjust stock', adjust, true), item.type === 'M' && can('items.parts') && act('Change parts list', editParts), can('items.change') && act('Change units', editUnits)],
      stats: [figure(`${item.unit} in stock`, qty(item.onhand)), figure('Average cost', cost(item.cost)), figure('Worth', money(item.value)),
        stat('Stock movements', 'movements', its, mine), item.type === 'M' && stat('Work orders', 'work-orders', its, mine)],
      tabs: [
        item.type === 'M' && ['Made of', subTable(parts, [['Item', 'sku'], ['Name', 'name', 'wide'], ['For one', 'qty', 'parts'], ['Unit', 'unit'], ['In stock', (p) => `${qty(p.onhand)} ${p.stockunit}`]],
          { link: (r) => `#/items/${r.itemid}`, empty: 'It has no parts list yet.' })],
        ['In and out of stock', moves],
      ],
    };
  },
});

recordPage('units', {
  kind: 'Unit of measure', what: 'unit of measure', right: 'units', title: (r) => `${r.code} ${r.name}`, fields: [
    { name: 'code', label: 'Code', max: 6, hint: 'Such as DOZ' }, { name: 'name', label: 'Name', max: 30 },
    { name: 'kind', label: 'Kind', type: 'choice', options: UNIT_KINDS, value: 'P', hint: 'Those of one kind convert by themselves' },
    { name: 'factor', label: 'Size', type: 'number', hint: 'How many it counts, or how many grams, millimeters, square centimeters, milliliters or minutes it is. 0 for a pack, as each item says what is in it' }],
});

// ---- Sales and purchase orders ----------------------------------

// Who or what a new one is for, when the address says so. If it can't be
// used, such as one that was archived, the field is just left to fill in
async function wanted(path, id) {
  if (!/^\d+$/.test(id || '')) return null;
  const record = await get(`${path}/${id}`).catch(() => null);
  return record?.active === 'Y' ? record : null;
}

// Both have the same form, with other words
function orderPages(name, o) {
  const amount = (list) => money(list.reduce((sum, l) => sum + Math.round((Number(l.qty) || 0) * (Number(l[o.price]) || 0) * 100) / 100, 0));
  const editor = (order, party) => {
    const lines = lineEditor([
      { name: 'sku', label: 'Item', from: 'item', fill: (item, set) => set(o.price, String(item[o.price])) },
      { name: 'qty', label: 'Quantity' }, { name: 'unit', label: 'Unit', units: (item) => item[o.unit] || item.unit, price: o.price, places: o.places }, { name: o.price, label: o.priceLabel }], order ? order.lines : [], { total: amount, least: order ? order.lines.length + 1 : 3 });
    return {
      lines, isNew: !order,
      fields: [{ name: o.party, label: o.partyLabel, type: 'pick', from: o.from }, dateField(), { name: 'ref', label: 'Their order number', max: 20 }],
      values: order ? { ...order, [o.party]: { id: order[o.party], text: order[o.partyName] } } : party ? { [o.party]: { id: party.id, text: party.name } } : {},
      save: async (values) => {
        const body = { ...values, lines: lines.read() };
        const saved = order ? await put(`/${name}/${order.id}`, { ...body, changed: order.changed }) : await post(`/${name}`, body);
        say(saved.status === 'H' ? `Order ${saved.id} was saved on hold: it goes over the credit limit.` : `Order ${saved.id} was saved.`, saved.status === 'H' ? 'bad' : 'good');
        go(`#/${name}/${saved.id}`);
      },
    };
  };
  pages[`${name}/new`] = async (_, query) => {
    const edit = editor(null, await wanted(`/${o.partyPage}`, query[o.party]));
    sheet('New', { kind: o.kind, heading: `New ${o.kind.toLowerCase()}`, stages: o.stages, stage: 'O', rare: 'HX', edit, tabs: [['Order lines', edit.lines.node]] });
  };
  pages[`${name}/one`] = async ([id]) => {
    const order = await get(`/${name}/${id}`);
    const started = order.lines.some((l) => l[o.done] > 0);
    const unfinished = ['O', 'H'].includes(order.status);
    const move = () => {
      const left = order.lines.map((l) => ({ ...l, left: Number((l.qty - l[o.done]).toFixed(3)) }));
      const moveFields = o.moveFields.filter((f) => can(f.needs));
      const inputs = left.map((l) => h('input', { inputmode: 'decimal', value: String(l.left), 'aria-label': `${o.verb} ${l.sku}` }));
      dialog(`${o.verb} order ${id}`, {
        wide: true, fields: [dateField(), ...moveFields], button: o.verb,
        more: [h('div', { class: 'scroll' }, h('table', { class: 'edit' },
          h('thead', {}, h('tr', {}, h('th', {}, 'Item'), h('th', {}, 'Name'), h('th', { class: 'num' }, 'Left'), h('th', { class: 'num' }, o.now), h('th', {}, 'Unit'))),
          h('tbody', {}, left.map((l, i) => h('tr', { 'data-used': '' }, h('td', {}, l.sku), h('td', { class: 'wide' }, l.name), h('td', { class: 'num' }, qty(l.left)), h('td', { class: 'num' }, inputs[i]), h('td', {}, l.unit))))))],
        save: async (values) => {
          const made = await post(`/${name}/${id}/${o.move}`, { ...values, lines: inputs.map((input) => ({ qty: input.value.trim() })) });
          say(`${o.madeName} ${made.id} was made.`);
          go(`#/${o.madePage}/${made.id}`);
        },
      });
    };
    const its = [[[o.link, 'is', order.id]]];
    const edit = unfinished && !started && order.active === 'Y' && can(`${o.right}.change`) && editor(order);
    sheet(String(id), {
      kind: o.kind, heading: `${id}`, stages: o.stages, stage: order.status, rare: 'HX',
      actions: [
        order.status === 'O' && can(o.moveRight) && act(o.verb, move, true),
        order.status === 'H' && can(`${o.right}.release`) && act('Release from hold', () => ask(`Release order ${id}?`, 'It goes over the customer\'s credit limit.', 'Release', `/${name}/${id}/release`, () => { say('The order was released.'); render(); }), true),
        o.picks && order.status === 'O' && link('Picking list', `#/${name}/${id}/pick`),
        unfinished && can(`${o.right}.cancel`) && act('Cancel order', () => ask(`Cancel order ${id}?`, started ? `What has already been ${o.doneWord} stays as it is.` : 'Nothing on it has been handled yet.', 'Cancel the order', `/${name}/${id}/cancel`, () => { say('The order was cancelled.'); render(); }))],
      menu: [link(`Open the ${o.partyLabel.toLowerCase()}`, `#/${o.partyPage}/${order[o.party]}`), !unfinished && archiver(`/${name}`, o.right, order, `Order ${id}`)],
      stats: o.after.map(([label, list]) => stat(label, list, its, only(o.link, order.id, order.id))),
      ribbon: archived(order) || (order.status === 'X' && ['Cancelled', 'bad']),
      foot: lastChanged(order),
      ...(edit ? { edit, tabs: [['Order lines', edit.lines.node]] } : {
        groups: [[[o.partyLabel, to(`${o.partyPage}/${order[o.party]}`, order[o.partyName])], ['Date', order.date]], [['Their order number', order.ref]]],
        tabs: [['Order lines', subTable(order.lines, [['Item', 'sku'], ['Name', 'name', 'wide'], ['Quantity', 'qty', 'qty'], ['Unit', 'unit'], [o.doneLabel, o.done, 'qty'], [o.priceLabel, o.price, o.format],
          ['Amount', (l) => Math.round(l.qty * l[o.price] * 100) / 100, 'money']], { link: (l) => `#/items/${l.itemid}`, foot: (n) => totalRow(n, 'Total', order.total) })]],
      }),
    });
  };
}
orderPages('orders', {
  kind: 'Sales order', right: 'orders', moveRight: 'orders.ship', picks: true, stages: ORDER, party: 'custid', partyName: 'custname', partyLabel: 'Customer', partyPage: 'customers', from: 'customer',
  price: 'price', priceLabel: 'Price', places: 2, unit: 'sellunit', format: 'money', done: 'shipped', doneLabel: 'Shipped', doneWord: 'shipped', verb: 'Ship', move: 'ship', now: 'Ship now',
  madeName: 'Shipment', madePage: 'shipments', link: 'orderid', after: [['Shipments', 'shipments'], ['Invoices', 'invoices']],
  moveFields: [{ name: 'carrier', label: 'Carrier', max: 20 }, { name: 'tracking', label: 'Tracking', max: 30 }, { name: 'freight', label: 'Freight to charge', type: 'number', needs: 'money.price' }],
});
orderPages('purchase-orders', {
  kind: 'Purchase order', right: 'pos', moveRight: 'pos.receive', stages: PO, party: 'vendid', partyName: 'vendname', partyLabel: 'Vendor', partyPage: 'vendors', from: 'vendor',
  price: 'cost', priceLabel: 'Cost', places: 4, unit: 'buyunit', format: 'cost', done: 'received', doneLabel: 'Received', doneWord: 'received', verb: 'Receive', move: 'receive', now: 'Received now',
  madeName: 'Receipt', madePage: 'receipts', link: 'poid', after: [['Receipts', 'receipts'], ['Bills', 'bills']],
  moveFields: [{ name: 'ref', label: 'Packing slip', max: 20 }],
});

// What to take from the shelves for an order, to print
pages['orders/pick'] = async ([id]) => {
  const order = await get(`/orders/${id}/picking`);
  show('Picking list', act('Print', () => print(), true),
    h('div', { class: 'sheet' }, h('div', { class: 'titles' }, h('span', {}, 'Picking list for sales order'), h('h2', {}, id)),
      h('div', { class: 'groups' }, [[['Customer', order.custname], ['Order date', order.date]], [['Their number', order.ref || '–'], ['Printed', me.today]]].map((g) => h('dl', {}, g.map(([k, v]) => h('div', {}, h('dt', {}, k), h('dd', {}, v)))))),
      table(order.lines, [['Item', 'sku'], ['Name', 'name', 'wide'], ['To pick', 'leftqty', 'qty'], ['Unit', 'unit'],
        ['In stock', (l) => (l.onhand < l.leftstock ? h('span', { class: 'late' }, `${qty(l.onhand)} ${l.stockunit}, short`) : `${qty(l.onhand)} ${l.stockunit}`)], ['Picked', () => '________']], { empty: 'Everything has shipped.' })));
};

// ---- Shipments and receipts, invoices and bills -----------------

const LINES = (price, format) => [['Item', 'sku'], ['Name', 'name', 'wide'], ['Quantity', 'qty', 'qty'], ['Unit', 'unit'], [price === 'cost' ? 'Cost' : 'Price', price, format]];

pages['shipments/one'] = async ([id]) => {
  const s = await get(`/shipments/${id}`);
  sheet(id, {
    kind: 'Shipment', stages: { S: 'Shipped', I: 'Invoiced' }, stage: s.invoiceid ? 'I' : 'S', ribbon: archived(s),
    menu: s.invoiceid > 0 && archiver('/shipments', 'shipments', s, `Shipment ${id}`),
    actions: can('invoices.add') && !s.invoiceid && act('Invoice', () => dialog(`Invoice shipment ${id}`, {
      about: `It is due in ${me.company.invdays} days.`, fields: [dateField('Invoice date')], button: 'Post the invoice',
      save: async (v) => { const made = await post(`/shipments/${id}/invoice`, v); say(`Invoice ${made.id} was posted.`); go(`#/invoices/${made.id}`); },
    }), true),
    groups: [[['Customer', to(`customers/${s.custid}`, s.custname)], ['Order', to(`orders/${s.orderid}`, s.orderid)], ['Invoice', s.invoiceid ? to(`invoices/${s.invoiceid}`, s.invoiceid) : 'Not yet']],
      [['Shipped', `${s.date} by ${s.shippedby}`], ['Carrier', s.carrier], ['Tracking', s.tracking], ['Freight', money(s.freight)]]],
    tabs: [['What was shipped', subTable(s.lines, LINES('price', 'money'), { link: (l) => `#/items/${l.itemid}` })]],
  });
};

pages['receipts/one'] = async ([id]) => {
  const r = await get(`/receipts/${id}`);
  sheet(id, {
    kind: 'Receipt', stages: { R: 'Received', B: 'Billed' }, stage: r.billid ? 'B' : 'R', ribbon: archived(r),
    menu: r.billid > 0 && archiver('/receipts', 'receipts', r, `Receipt ${id}`),
    actions: can('bills.add') && !r.billid && act('Enter the bill', () => dialog(`Bill for receipt ${id}`, {
      about: isHidden(r.goods) ? undefined : `At the costs on the order, the goods come to ${money(r.goods)}.`, button: 'Post the bill',
      fields: [{ name: 'ref', label: 'Number on their bill', max: 20 }, dateField('Bill date'), { name: 'goods', label: 'For goods', type: 'number', value: r.goods?.toFixed(2) }, { name: 'freight', label: 'Freight, etc.', type: 'number' }],
      save: async (v) => { const made = await post(`/receipts/${id}/bill`, v); say(`Bill ${made.id} was posted. It is due on ${made.due}.`); go(`#/bills/${made.id}`); },
    }), true),
    groups: [[['Vendor', to(`vendors/${r.vendid}`, r.vendname)], ['Order', to(`purchase-orders/${r.poid}`, r.poid)], ['Bill', r.billid ? to(`bills/${r.billid}`, r.billid) : 'Not yet']],
      [['Received', `${r.date} by ${r.receivedby}`], ['Packing slip', r.ref], ['Goods', money(r.goods)]]],
    tabs: [['What came', subTable(r.lines, LINES('cost', 'cost'), { link: (l) => `#/items/${l.itemid}` })]],
  });
};

function owedPages(name, o) {
  pages[`${name}/one`] = async ([id]) => {
    const d = await get(`/${name}/${id}`);
    const { owed } = d;
    const known = !isHidden(owed);
    const sums = !isHidden(d.total) && h('dl', { class: 'sums' }, [['Goods', d.goods], ['Freight', d.freight], d.tax !== undefined && ['Tax', d.tax], ['Total', d.total], ['Paid', d.paid], d.credited > 0 && ['Credited', d.credited], ['Still owed', owed]].filter(Boolean)
      .map(([label, value]) => h('div', {}, h('dt', {}, label), h('dd', {}, money(value)))));
    sheet(id, {
      kind: o.kind, stages: known && { P: 'Posted', D: 'Paid' }, stage: owed > 0 ? 'P' : 'D',
      ribbon: archived(d) || (known && (d.credited > 0 && d.credited >= d.total ? ['Credited', 'warn'] : owed > 0 ? d.late && ['Late', 'bad'] : ['Paid', 'good'])),
      menu: [!(owed > 0) && archiver(`/${name}`, name, d, `${o.kind} ${id}`)],
      actions: [can(`${name}.pay`) && owed > 0 && act(o.pay, () => dialog(`${o.pay}: ${o.kind.toLowerCase()} ${id}`, {
        about: `${money(owed)} is still owed.`, button: 'Post the payment',
        fields: [{ name: 'amount', label: 'Amount', type: 'number', value: owed.toFixed(2) }, dateField('Paid on'), { name: 'ref', label: 'Reference', max: 20, hint: 'Such as a check number' }],
        save: async (v) => { await post(`/${name}/${id}/payments`, v); say('The payment was posted.'); render(); },
      }), true), o.more && o.more(d)],
      groups: [[[o.partyLabel, to(`${o.partyPage}/${d[o.party]}`, d[o.partyName])], ...o.facts(d)],
        [['Date', d.date], ['Due', late(d.due, d.late)], ['Entry', to(`entries/${d.entryid}`, d.entryid)], ['Posted by', d.postedby]]],
      tabs: [[o.linesName, [subTable(d.lines, LINES(o.price, o.format), { link: (l) => `#/items/${l.itemid}` }), sums]],
        [`Payments (${d.payments.length})`, subTable(d.payments, [['Date', 'date'], ['Amount', 'amount', 'money'], ['Reference', 'ref'], ['By', 'postedby'], ['Entry', (p) => to(`entries/${p.entryid}`, p.entryid)]], { empty: 'None yet.' })],
        o.after && o.after(d)],
    });
  };
}
owedPages('invoices', {
  kind: 'Invoice', party: 'custid', partyName: 'custname', partyLabel: 'Customer', partyPage: 'customers', pay: 'Take a payment', price: 'price', format: 'money', linesName: 'Invoice lines',
  facts: (d) => [['Order', to(`orders/${d.orderid}`, d.orderid)], ['Shipment', to(`shipments/${d.shipid}`, d.shipid)]],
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
  after: (d) => d.credits.length > 0 && [`Credit notes (${d.credits.length})`, subTable(d.credits, [['Note', 'id', 'id'], ['Date', 'date'], ['What', (c) => (c.kind === 'V' ? 'Voided' : 'Credited')], ['Reason', 'reason', 'wide'],
    ['Amount', 'total', 'money'], ['Refunded', 'refund', 'money'], ['Back in stock', (c) => (c.restock === 'Y' ? 'Yes' : 'No')], ['By', 'postedby'],
    ['Entry', (c) => (c.entryid ? to(`entries/${c.entryid}`, c.entryid) : '')]])],
});
owedPages('bills', {
  kind: 'Bill', party: 'vendid', partyName: 'vendname', partyLabel: 'Vendor', partyPage: 'vendors', pay: 'Pay', price: 'cost', format: 'cost', linesName: 'Bill lines',
  facts: (d) => [['Their number', d.ref], ['Order', to(`purchase-orders/${d.poid}`, d.poid)], ['Receipt', to(`receipts/${d.rcptid}`, d.rcptid)]],
});

function agedPage(name, title, label, list, field) {
  pages[name] = async () => {
    const rows = await get(`/${name}`);
    const parts = ['notdue', 'to30', 'to60', 'over60', 'total'];
    const sum = (key) => rows.reduce((total, r) => total + r[key], 0);
    show(title, null, h('p', { class: 'muted' }, 'By how many days late it is.'),
      table(rows, [[label, 'name', 'wide'], ['Not due', 'notdue', 'money'], ['1–30', 'to30', 'money'], ['31–60', 'to60', 'money'], ['Over 60', 'over60', 'money'], ['Total', 'total', 'money']],
        { link: (r) => `#/${list}?f=unpaid&${only(field, r.id, r.name)}`, empty: 'Nothing is owed.', foot: rows.length > 0 && h('tr', {}, h('td', {}, 'In all'), parts.map((key) => h('td', { class: 'num' }, money(sum(key))))) }));
  };
}
agedPage('receivables', 'Who owes what', 'Customer', 'invoices', 'custid');
agedPage('payables', 'What we owe', 'Vendor', 'bills', 'vendid');

// ---- Work orders ------------------------------------------------

pages['work-orders/new'] = async (_, query) => {
  const made = await wanted('/items', query.itemid);
  const unit = () => document.querySelector('[name=unit]');
  sheet('New', {
    kind: 'Work order', heading: 'New work order', stages: WORK, stage: 'O', rare: 'X', edit: {
      isNew: true, values: made?.type === 'M' ? { item: { id: made.sku, text: made.sku } } : {}, fields: [{ name: 'item', label: 'Item to make', type: 'pick', from: 'made', onpick: (item) => unit().offer(item.id) }, { name: 'qty', label: 'Quantity', type: 'number' }, { name: 'unit', label: 'Unit', type: 'unit', waits: true, itemid: made?.type === 'M' ? made.id : undefined }, dateField('Due')],
      save: async (v) => {
        const sku = document.querySelector('[name=item]').value.trim();
        const order = await post('/work-orders', { sku, qty: v.qty, unit: v.unit, date: v.date });
        say(`Work order ${order.id} was added.`);
        go(`#/work-orders/${order.id}`);
      },
    },
  });
  // Until it is known which item it is, its units aren't either
  document.querySelector('[name=item]').addEventListener('input', () => unit().offer());
};
pages['work-orders/one'] = async ([id]) => {
  const w = await get(`/work-orders/${id}`);
  const step = (title, about, name, fields, button, done) => () => dialog(title, {
    about, fields, button, save: async (v) => { await post(`/work-orders/${id}/${name}`, v); say(done); render(); },
  });
  sheet(id, {
    kind: 'Work order', stages: WORK, stage: w.status, rare: 'X', ribbon: archived(w) || (w.status === 'X' && ['Cancelled', 'bad']), foot: lastChanged(w),
    menu: ['D', 'X'].includes(w.status) && archiver('/work-orders', 'work', w, `Work order ${id}`),
    actions: [
      w.status === 'O' && can('work.issue') && act('Issue parts', step('Issue the parts', 'This takes all of them out of stock, or none if any is short.', 'issue', [dateField()], 'Issue', 'The parts were issued.'), true),
      w.status === 'I' && can('work.finish') && act('Finish', step('Finish the order', 'What was made goes into stock, at the cost of the parts.', 'finish', [{ name: 'qty', label: 'How many were made', type: 'number', value: String(w.qty) }, dateField()], 'Finish', 'The order is done.'), true),
      w.status === 'O' && can('work.cancel') && act('Cancel order', () => ask(`Cancel work order ${id}?`, 'Nothing has been taken out of stock for it.', 'Cancel the order', `/work-orders/${id}/cancel`, () => { say('The order was cancelled.'); render(); }))],
    groups: [[['Item', to(`items/${w.itemid}`, `${w.sku} ${w.name}`)], ['Quantity', `${qty(w.qty)} ${w.unit}`], ['Made', `${qty(w.doneqty)} ${w.unit}`]], [['Due', late(w.date, ['O', 'I'].includes(w.status) && w.date < me.today)], ['Cost of parts', money(w.cost)]]],
    tabs: [['Parts', subTable(w.parts, [['Item', 'sku'], ['Name', 'name', 'wide'], ['Needed', 'need', 'qty'], ['Unit', 'unit'],
      ['In stock', (p) => (w.status === 'O' && p.onhand < p.need ? h('span', { class: 'late' }, `${qty(p.onhand)} short`) : p.onhand), 'qty']], { link: (p) => `#/items/${p.itemid}` })]],
  });
};

// ---- Accounting -------------------------------------------------

recordPage('accounts', {
  kind: 'Account', right: 'accounts', id: 'acctno', title: (r) => `${r.acctno} ${r.name}`,
  fields: [{ name: 'acctno', label: 'Account number', max: 4, readonly: true, hint: '1000 to 9999' }, { name: 'name', label: 'Name', max: 40 },
    { name: 'type', label: 'Type', type: 'choice', options: ACCOUNT_TYPES, value: 'X' }],
  extra: (r) => ({ stats: [stat('Journal entries', 'entries', [[['account', 'is', r.acctno]]], only('account', r.acctno, `${r.acctno} ${r.name}`))] }),
});
pages['entries/new'] = async () => {
  const total = (list) => {
    const [debit, credit] = ['debit', 'credit'].map((side) => list.reduce((sum, l) => sum + (Number(l[side]) || 0), 0));
    return debit.toFixed(2) === credit.toFixed(2) ? `${money(debit)} both sides` : `${money(debit)} debit, ${money(credit)} credit`;
  };
  const lines = lineEditor([{ name: 'acctno', label: 'Account', from: 'account' }, { name: 'debit', label: 'Debit' }, { name: 'credit', label: 'Credit' }], [], { total, least: 4 });
  sheet('New', {
    kind: 'Journal entry', heading: 'New journal entry', tabs: [['Lines', lines.node]], edit: {
      isNew: true, fields: [dateField(), { name: 'descr', label: 'Description', max: 50 }],
      save: async (v) => { const made = await post('/entries', { ...v, lines: lines.read() }); say(`Entry ${made.id} was posted.`); go(`#/entries/${made.id}`); },
    },
  });
};
pages['entries/one'] = async ([id]) => {
  const e = await get(`/entries/${id}`);
  const side = (sign) => (l) => (isHidden(l.amount) ? undefined : l.amount * sign > 0 ? l.amount * sign : '');
  sheet(id, {
    kind: 'Journal entry', ribbon: archived(e) || (e.reversedby && ['Reversed', 'warn']), menu: archiver('/entries', 'entries', e, `Entry ${id}`),
    actions: can('entries.reverse') && e.source === 'MANUAL' && !e.reversedby && !e.reverses && act('Reverse', () => dialog(`Reverse entry ${id}`, {
      about: 'This posts its opposite. A posted entry can\'t be changed or removed.', fields: [dateField()], button: 'Reverse',
      save: async (v) => { const made = await post(`/entries/${id}/reverse`, v); say(`Entry ${made.id} reverses entry ${id}.`); go(`#/entries/${made.id}`); },
    })),
    groups: [[['Date', e.date], ['Description', e.descr]], [['Posted by', e.postedby], e.reverses && ['Reverses', to(`entries/${e.reverses}`, e.reverses)], e.reversedby && ['Reversed by', to(`entries/${e.reversedby}`, e.reversedby)]]],
    tabs: [['Lines', subTable(e.lines, [['Account', 'acctno', 'id'], ['Name', 'name', 'wide'], ['Debit', side(1), 'money'], ['Credit', side(-1), 'money']], {
      link: (l) => `#/entries?${only('account', l.acctno, `${l.acctno} ${l.name}`)}`, foot: !isHidden(e.total) && h('tr', {}, h('td', { colspan: 2 }, 'Total'), h('td', { class: 'num' }, money(e.total)), h('td', { class: 'num' }, money(e.total))),
    })]],
  });
};
pages.balances = async (_, query) => {
  const day = query.date || me.today;
  const rows = await get('/balances', { date: day });
  const side = (sign) => rows.reduce((sum, r) => sum + Math.max(0, sign * r.balance), 0);
  show('Trial balance', { center: h('label', { class: 'inline' }, 'At the end of', h('input', { type: 'date', value: day, onchange: (e) => { if (e.target.value) go(`#/balances?date=${e.target.value}`); } })) },
    table(rows, [['Account', 'acctno', 'id'], ['Name', 'name', 'wide'], ['Type', (r) => ACCOUNT_TYPES[r.type]], ['Debit', (r) => (r.balance > 0 ? r.balance : ''), 'money'], ['Credit', (r) => (r.balance < 0 ? -r.balance : ''), 'money']], {
      link: (r) => `#/entries?${only('account', r.acctno, `${r.acctno} ${r.name}`)}`, empty: 'Nothing was posted by then.', foot: h('tr', {}, h('td', { colspan: 3 }, 'Total'), h('td', { class: 'num' }, money(side(1))), h('td', { class: 'num' }, money(side(-1)))),
    }));
};

// ---- Users, roles and settings ----------------------------------

recordPage('users', {
  kind: 'User', fields: async () => [{ name: 'username', label: 'User name', max: 30 }, { name: 'name', label: 'Name', max: 40 },
    { name: 'ibmiuser', label: 'IBM i user', max: 10, hint: 'Lets them use the 5250 screens' }, ACTIVE_FIELD,
    { name: 'roles', label: 'Roles', type: 'ticks', hint: 'What they allow adds up.', options: (await get('/roles')).filter((r) => r.active === 'Y').map((r) => ({ value: r.id, label: r.name, about: r.about })) }],
  extra: (u) => ({
    note: !me.company.main && 'Only the roles can be changed here, and they count only in this company. The rest is changed in the main company.',
    ribbon: u.active === 'N' && ['Not active'],
    actions: me.company.main && u.active === 'Y' && act('Make a web password code', async () => {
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
recordPage('roles', {
  kind: 'Role', may: (r) => r.isadmin !== 'Y', fields: async () => [
    { name: 'name', label: 'Role', max: 30 }, { name: 'about', label: 'What it is for', max: 60 }, ACTIVE_FIELD,
    { name: 'rights', label: 'What it allows', type: 'ticks', hint: 'What a right needs is added when you save. Without the amounts at the end, those are left out of everything.',
      options: (await get('/rights')).map((r) => ({ value: r.code, label: r.name, group: r.area })) }],
  extra: (r) => ({ note: r.isadmin === 'Y' && 'The administrator role always has every right, and can\'t be changed.' }),
});

pages.settings = async () => {
  const s = await get('/settings');
  const fields = [
    { name: 'name', label: 'Company name', max: 40 }, { name: 'address', label: 'Address', max: 40 }, { name: 'city', label: 'City', max: 30 },
    { name: 'region', label: 'State', max: 20 }, { name: 'postcode', label: 'Postal code', max: 12 }, { name: 'phone', label: 'Phone', max: 20 },
    { name: 'email', label: 'Email', max: 60 }, { name: 'taxno', label: 'Tax number', max: 20 },
    { name: 'invdays', label: 'Invoices are due in, days', type: 'number' }, { name: 'taxrate', label: 'Tax rate for new customers, %', type: 'number' },
    { name: 'creditlim', label: 'Credit limit for new customers', type: 'number' }, { name: 'terms', label: 'Days to pay new vendors', type: 'number' }];
  const foot = `Library ${s.library}${s.changedby ? `. Last changed ${s.changed.slice(0, 10)} by ${s.changedby}` : ''}`;
  const o = { kind: 'Company settings', heading: s.name || 'This company', foot };
  if (!can('settings.change')) {
    const known = fields.map((f) => [f.label, String(s[f.name])]);
    sheet('Company settings', { ...o, groups: [known.slice(0, 8), known.slice(8)], tabs: [['Accounts Keel posts to', subTable(s.accounts, [['For', 'name', 'wide'], ['Account', 'acctno', 'id'], ['Name', 'acctname', 'wide']])]] });
    return;
  }
  const inputs = s.accounts.map((a) => pick('account', { id: a.acctno, text: String(a.acctno) }, { label: a.name, onpick: (row) => { inputs[s.accounts.indexOf(a)].about.textContent = row.name; } }));
  const rows = s.accounts.map((a, i) => {
    inputs[i].about = h('td', { class: 'wide muted' }, a.acctname);
    return h('tr', { 'data-used': '' }, h('td', { class: 'wide' }, a.name), h('td', { class: 'what' }, inputs[i]), inputs[i].about);
  });
  sheet('Company settings', {
    ...o, tabs: [['Accounts Keel posts to', h('div', { class: 'scroll' }, h('table', { class: 'edit' }, h('thead', {}, h('tr', {}, h('th', {}, 'For'), h('th', {}, 'Account'), h('th', {}, 'Name'))), h('tbody', {}, rows)))]],
    edit: {
      fields, values: s, save: async (values) => {
        for (const f of fields) if (f.type === 'number' && values[f.name] === '') values[f.name] = 0;
        await put('/settings', { ...values, accounts: s.accounts.map((a, i) => ({ code: a.code, acctno: inputs[i].input.value.trim() })), changed: s.changed });
        setMe(await get('/session'));
        say('The settings were saved.');
        render();
      },
    },
  });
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
  sheet('My account', {
    kind: 'My account', heading: me.name, groups: [[['User name', me.username], [me.companies.length > 1 ? 'Roles in this company' : 'Roles', me.roles.join(', ') || 'None yet']],
      [['Password', 'To change it, ask an administrator for a code, then use it on the sign-in page.']]],
    actions: tokenMaker(true),
    tabs: [['Tokens for programs', [
    table(tokens, [['For', 'name', 'wide'], ...(me.companies.length > 1 ? [['Company', 'company', 'wide']] : []), ['Made', 'created'], ['Works until', 'expires'], ['', (t) => h('button', {
      type: 'button', onclick: async () => { try { await call('DELETE', `/tokens/${t.id}`); say(`The token for ${t.name} no longer works.`); render(); } catch (error) { oops(error); } },
    }, 'Take back')]], { empty: 'You have none.' }),
    h('p', { class: 'muted' }, 'What programs can do is described at ', h('a', { href: '/api/openapi.json' }, '/api/openapi.json'), `. AI tools connect to ${location.origin}/mcp, with a token.`)]]],
  });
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
        setMe(await get('/session'));
        render();
      },
    }),
    h('p', {}, h('a', { href: '#', onclick: (e) => { e.preventDefault(); signInPage('', !withCode); } }, withCode ? 'I have a password' : 'I have a code to set my password')))));
  root.querySelector('input').focus();
}

page.signedOut = () => signInPage('You were signed out. Sign in again.');
page.signOut = async () => {
  if (!mayLeave()) return;
  await call('DELETE', '/session').catch(() => {});
  setMe(null);
  history.replaceState(null, '', '#/home');
  signInPage();
};

// ---- Finding the page -------------------------------------------

let renders = 0;
let here = location.hash;
page.render = async () => {
  if (!me) return;
  const mine = (renders += 1);
  here = location.hash;
  for (const box of document.querySelectorAll('dialog')) box.close();
  page.gone.abort();
  page.gone = new AbortController();
  const [where, search] = here.replace(/^#\/?/, '').split('?');
  const [name, id, more] = (where || 'home').split('/');
  const key = id === undefined ? name : id === 'new' ? `${name}/new` : `${name}/${more || 'one'}`;
  try {
    if (!Object.hasOwn(pages, key)) throw new ApiError(404, { message: 'There is no such page.' });
    if (!mayOpen(`#/${name}`)) throw new ApiError(403, { message: 'Your roles don\'t let you open that page.' });
    await pages[key]([id], Object.fromEntries(new URLSearchParams(search)));
    if (mine === renders) scrollTo(0, 0);
  } catch (error) {
    if (mine === renders) oops(error);
  }
};

addEventListener('hashchange', () => {
  if (mayLeave()) render(); else history.pushState(null, '', here);
});
addEventListener('beforeunload', (e) => { if (dirty) e.preventDefault(); });
try {
  setMe(await get('/session'));
  render();
} catch (error) {
  signInPage(error.status === 401 ? '' : error.message);
}
