// What Keel's apps, menus and lists have in them. This is only a
// description: list.js and app.js draw it, and the API decides what
// anyone may see.

export const ORDER = { O: 'Open', H: 'On hold', S: 'Shipped', X: 'Cancelled' };
export const PO = { O: 'Open', R: 'Received', X: 'Cancelled' };
export const WORK = { O: 'Open', I: 'Parts issued', D: 'Done', X: 'Cancelled' };
export const ACCOUNT_TYPES = { A: 'Asset', L: 'Liability', E: 'Equity', I: 'Income', X: 'Expense' };
export const ITEM_TYPES = { B: 'Bought', M: 'Made here' };
export const MOVES = { R: 'Received', S: 'Shipped', A: 'Adjusted', I: 'Issued to work order', P: 'Made' };
export const YES_NO = { Y: 'Yes', N: 'No' };
export const UNIT_KINDS = { C: 'Count', W: 'Weight', L: 'Length', A: 'Area', V: 'Volume', T: 'Time', P: 'Pack' };
// What the size of a unit is in, by its kind
export const UNIT_SIZES = { C: '', W: 'g', L: 'mm', A: 'cm²', V: 'ml', T: 'min', P: '' };
const SOURCES = { MANUAL: 'By hand', INVOICE: 'Invoice', BILL: 'Bill', STOCK: 'Stock' };

// ---- Apps and their menus ---------------------------------------

// A menu is [name, where to] or [name, [[name, where to], ...]]
export const APPS = [
  { id: 'dashboard', name: 'At a glance', tone: 'slate', menus: [['At a glance', 'dashboard']] },
  { id: 'sales', name: 'Sales', tone: 'orange', menus: [
    ['Orders', [['Sales orders', 'orders'], ['Customers', 'customers']]],
    ['To do', [['Orders to ship', 'orders?f=open'], ['Orders on hold', 'orders?f=hold'], ['Shipments to invoice', 'shipments?f=todo']]],
    ['Items', 'items']] },
  { id: 'purchasing', name: 'Purchasing', tone: 'purple', menus: [
    ['Orders', [['Purchase orders', 'purchase-orders'], ['Vendors', 'vendors']]],
    ['To do', [['Orders to receive', 'purchase-orders?f=open'], ['Receipts to bill', 'receipts?f=todo'], ['Items to reorder', 'items?f=low']]],
    ['Items', 'items']] },
  { id: 'inventory', name: 'Inventory', tone: 'teal', menus: [
    ['Items', [['Items', 'items'], ['Items to reorder', 'items?f=low'], ['Units of measure', 'units']]],
    ['Shipping', [['Orders to ship', 'orders?f=open'], ['Shipments', 'shipments']]],
    ['Receiving', [['Orders to receive', 'purchase-orders?f=open'], ['Receipts', 'receipts']]],
    ['Stock movements', 'movements']] },
  { id: 'manufacturing', name: 'Manufacturing', tone: 'red', menus: [
    ['Work orders', [['Work orders', 'work-orders'], ['Unfinished', 'work-orders?f=todo']]],
    ['Items made here', 'items?f=made']] },
  { id: 'accounting', name: 'Accounting', tone: 'blue', menus: [
    ['Customers', [['Invoices', 'invoices'], ['Shipments to invoice', 'shipments?f=todo'], ['Customers', 'customers']]],
    ['Vendors', [['Bills', 'bills'], ['Receipts to bill', 'receipts?f=todo'], ['Vendors', 'vendors']]],
    ['Books', [['Journal entries', 'entries'], ['Accounts', 'accounts']]],
    ['Reports', [['Who owes what', 'receivables'], ['What we owe', 'payables'], ['Trial balance', 'balances']]]] },
  { id: 'settings', name: 'Settings', tone: 'grey', menus: [
    ['Company settings', 'settings'], ['People', [['Users', 'users'], ['Roles', 'roles']]], ['Tokens', 'all-tokens']] },
];

// ---- Lists ------------------------------------------------------

// fields:  what can be searched: { label, type, options, needs }. Needs is
//          the right to see it, for amounts
// columns: field names, or [name, { format, wide, tag, late }]
// search:  what typing in the search box offers to look in
// filters: groups of { id, label, where }. Those of one group add up, and
//          where is a list of conditions of which one is enough
// dates:   the fields with a filter by month, quarter and year
// groups:  the fields offered to group by
const text = (label, more = {}) => ({ label, type: 'text', ...more });
const number = (label, more = {}) => ({ label, type: 'number', ...more });
const date = (label) => ({ label, type: 'date' });
const choice = (label, options, more = {}) => ({ label, type: 'choice', options, ...more });
const ARCHIVED = [{ id: 'archived', label: 'Archived', where: [['active', 'is', 'N']] }];
const PRICE = { needs: 'money.price' };
const COST = { needs: 'money.cost' };

const partner = {
  fields: { name: text('Name'), contact: text('Contact'), phone: text('Phone'), email: text('Email'), address: text('Address'), city: text('City'), region: text('State'), postcode: text('Postal code'), changedby: text('Changed by') },
  columns: [['name', { wide: true }], 'contact', 'phone', 'email', 'city', 'region'],
  search: ['name', 'contact', 'city', 'email', 'phone'], filters: [ARCHIVED], groups: ['city', 'region'], sort: 'name',
};

export const VIEWS = {
  customers: { ...partner, title: 'Customers', right: 'customers', add: 'customers.add',
    fields: { ...partner.fields, creditlim: number('Credit limit', { needs: 'money.credit' }), taxrate: number('Tax rate, %') } },
  vendors: { ...partner, title: 'Vendors', right: 'vendors', add: 'vendors.add', fields: { ...partner.fields, terms: number('Days to pay') } },

  items: { title: 'Items', right: 'items', add: 'items.add', sort: 'sku',
    fields: { what: text('Item'), sku: text('Item code'), name: text('Name'), type: choice('Type', ITEM_TYPES), unit: text('Unit'), sellunit: text('Sold in'), buyunit: text('Bought in'), onhand: number('In stock'), reorder: number('Reorder at'),
      cost: number('Average cost', COST), value: number('Worth', COST), price: number('Price', PRICE), changedby: text('Changed by') },
    columns: ['sku', ['name', { wide: true }], 'type', ['onhand', { format: 'qty', late: (r) => r.low === 'Y' && 'low' }], 'unit', ['cost', { format: 'cost' }], ['value', { format: 'money', sum: true }], ['price', { format: 'money' }]],
    search: ['what', 'type'], groups: ['type', 'unit'],
    filters: [[{ id: 'low', label: 'To reorder', where: [['low', 'is', 'Y']] }, { id: 'instock', label: 'In stock', where: [['onhand', 'gt', 0]] }, { id: 'none', label: 'None in stock', where: [['onhand', 'le', 0]] }],
      [{ id: 'made', label: 'Made here', where: [['type', 'is', 'M']] }, { id: 'bought', label: 'Bought', where: [['type', 'is', 'B']] }], ARCHIVED] },

  units: { title: 'Units of measure', right: 'units', add: 'units.add', sort: 'code',
    fields: { what: text('Unit'), code: text('Code'), name: text('Name'), kind: choice('Kind', UNIT_KINDS), factor: number('Size'), changedby: text('Changed by') },
    columns: ['code', ['name', { wide: true }], 'kind', ['factor', { text: (r) => (r.kind === 'P' ? 'Set for each item' : `${r.factor} ${UNIT_SIZES[r.kind]}`) }]],
    search: ['what', 'kind'], groups: ['kind'],
    filters: [Object.entries(UNIT_KINDS).map(([code, label]) => ({ id: label.toLowerCase(), label, where: [['kind', 'is', code]] })), ARCHIVED] },

  movements: { title: 'Stock movements', right: 'moves', archive: 'items.archive', sort: '-date', link: (r) => `items/${r.itemid}`,
    fields: { what: text('Item'), sku: text('Item code'), name: text('Name'), date: date('Date'), kind: choice('What', MOVES), qty: number('Quantity'), unit: text('Unit'), value: number('Value', COST), ref: text('Reference'), movedby: text('By'), itemid: number('Item no.'), entryid: number('Entry') },
    columns: ['date', 'sku', ['name', { wide: true }], 'kind', ['qty', { format: 'qty', sum: true }], 'unit', ['value', { format: 'money', sum: true }], 'ref', 'movedby'],
    search: ['what', 'ref', 'kind', 'movedby'], dates: ['date'], groups: ['sku', 'kind', 'date', 'movedby'],
    filters: [[{ id: 'in', label: 'Into stock', where: [['qty', 'gt', 0]] }, { id: 'out', label: 'Out of stock', where: [['qty', 'lt', 0]] }], ARCHIVED] },

  orders: { title: 'Sales orders', right: 'orders', add: 'orders.add', newFor: 'custid', sort: '-id',
    fields: { id: number('Order'), custname: text('Customer', { pick: true }), custid: number('Customer no.'), date: date('Date'), ref: text('Their number'), total: number('Total', PRICE), status: choice('Status', ORDER), changedby: text('Changed by') },
    columns: ['id', 'date', ['custname', { wide: true }], 'ref', ['total', { format: 'money', sum: true }], ['status', { tag: { O: 'warn', H: 'bad', S: 'good', X: '' } }]],
    search: ['custname', 'id', 'ref', 'status'], dates: ['date'], groups: ['custname', 'status', 'date', 'changedby'],
    filters: [[{ id: 'open', label: 'To ship', where: [['status', 'is', 'O']] }, { id: 'hold', label: 'On hold', where: [['status', 'is', 'H']] }, { id: 'shipped', label: 'Shipped', where: [['status', 'is', 'S']] }, { id: 'cancelled', label: 'Cancelled', where: [['status', 'is', 'X']] }], ARCHIVED] },

  shipments: { title: 'Shipments', right: 'shipments', sort: '-id',
    fields: { id: number('Shipment'), date: date('Date'), orderid: number('Order'), custname: text('Customer', { pick: true }), custid: number('Customer no.'), carrier: text('Carrier', { pick: true }), tracking: text('Tracking'), freight: number('Freight', PRICE), invoiceid: number('Invoice'), shippedby: text('Shipped by') },
    columns: ['id', 'date', 'orderid', ['custname', { wide: true }], 'carrier', 'tracking', ['freight', { format: 'money', sum: true }], ['invoiceid', { none: ['To invoice', 'warn'] }]],
    search: ['custname', 'id', 'orderid', 'carrier', 'tracking'], dates: ['date'], groups: ['custname', 'carrier', 'date', 'shippedby'],
    filters: [[{ id: 'todo', label: 'To invoice', where: [['invoiced', 'is', 'N']] }, { id: 'done', label: 'Invoiced', where: [['invoiced', 'is', 'Y']] }], ARCHIVED] },

  invoices: { title: 'Invoices', right: 'invoices', sort: '-id',
    fields: { id: number('Invoice'), custname: text('Customer', { pick: true }), custid: number('Customer no.'), orderid: number('Order'), shipid: number('Shipment'), date: date('Date'), due: date('Due'), total: number('Total', PRICE), paid: number('Paid', PRICE), credited: number('Credited', PRICE), owed: number('Still owed', PRICE), postedby: text('Posted by') },
    columns: ['id', ['custname', { wide: true }], 'date', ['due', { late: (r) => r.late && 'late' }], 'orderid', ['total', { format: 'money', sum: true }], ['owed', { format: 'money', sum: true }]],
    search: ['custname', 'id', 'orderid'], dates: ['date', 'due'], groups: ['custname', 'date', 'due', 'postedby'],
    filters: [[{ id: 'unpaid', label: 'Unpaid', where: [['unpaid', 'is', 'Y']] }, { id: 'paid', label: 'Paid', where: [['unpaid', 'is', 'N']] }], [{ id: 'late', label: 'Late', where: [['late', 'is', 1]] }], ARCHIVED] },

  'purchase-orders': { title: 'Purchase orders', right: 'pos', add: 'pos.add', newFor: 'vendid', sort: '-id',
    fields: { id: number('Order'), vendname: text('Vendor', { pick: true }), vendid: number('Vendor no.'), date: date('Date'), ref: text('Their number'), total: number('Total', COST), status: choice('Status', PO), changedby: text('Changed by') },
    columns: ['id', 'date', ['vendname', { wide: true }], 'ref', ['total', { format: 'money', sum: true }], ['status', { tag: { O: 'warn', R: 'good', X: '' } }]],
    search: ['vendname', 'id', 'ref', 'status'], dates: ['date'], groups: ['vendname', 'status', 'date', 'changedby'],
    filters: [[{ id: 'open', label: 'To receive', where: [['status', 'is', 'O']] }, { id: 'received', label: 'Received', where: [['status', 'is', 'R']] }, { id: 'cancelled', label: 'Cancelled', where: [['status', 'is', 'X']] }], ARCHIVED] },

  receipts: { title: 'Receipts', right: 'receipts', sort: '-id',
    fields: { id: number('Receipt'), date: date('Date'), poid: number('Order'), vendname: text('Vendor', { pick: true }), vendid: number('Vendor no.'), ref: text('Packing slip'), goods: number('Goods', COST), billid: number('Bill'), receivedby: text('Received by') },
    columns: ['id', 'date', 'poid', ['vendname', { wide: true }], 'ref', ['goods', { format: 'money', sum: true }], ['billid', { none: ['No bill', 'warn'] }]],
    search: ['vendname', 'id', 'poid', 'ref'], dates: ['date'], groups: ['vendname', 'date', 'receivedby'],
    filters: [[{ id: 'todo', label: 'Without a bill', where: [['billed', 'is', 'N']] }, { id: 'done', label: 'Billed', where: [['billed', 'is', 'Y']] }], ARCHIVED] },

  bills: { title: 'Bills', right: 'bills', sort: '-id',
    fields: { id: number('Bill'), vendname: text('Vendor', { pick: true }), vendid: number('Vendor no.'), ref: text('Their number'), poid: number('Order'), rcptid: number('Receipt'), date: date('Date'), due: date('Due'), total: number('Total', COST), paid: number('Paid', COST), owed: number('Still owed', COST), postedby: text('Posted by') },
    columns: ['id', ['vendname', { wide: true }], 'ref', 'date', ['due', { late: (r) => r.late && 'late' }], ['total', { format: 'money', sum: true }], ['owed', { format: 'money', sum: true }]],
    search: ['vendname', 'id', 'ref', 'poid'], dates: ['date', 'due'], groups: ['vendname', 'date', 'due', 'postedby'],
    filters: [[{ id: 'unpaid', label: 'Unpaid', where: [['unpaid', 'is', 'Y']] }, { id: 'paid', label: 'Paid', where: [['unpaid', 'is', 'N']] }], [{ id: 'late', label: 'Late', where: [['late', 'is', 1]] }], ARCHIVED] },

  'work-orders': { title: 'Work orders', right: 'work', add: 'work.add', newFor: 'itemid', sort: '-id',
    fields: { id: number('Order'), what: text('Item'), sku: text('Item code'), itemid: number('Item no.'), name: text('Name'), qty: number('Quantity'), unit: text('Unit'), date: date('Due'), doneqty: number('Made'), cost: number('Cost of parts', COST), status: choice('Status', WORK), changedby: text('Changed by') },
    columns: ['id', 'sku', ['name', { wide: true }], ['qty', { format: 'qty', sum: true }], 'unit', 'date', ['doneqty', { format: 'qty', sum: true }], ['cost', { format: 'money', sum: true }], ['status', { tag: { O: 'warn', I: 'warn', D: 'good', X: '' } }]],
    search: ['what', 'id', 'status'], dates: ['date'], groups: ['sku', 'status', 'date', 'changedby'],
    filters: [[{ id: 'todo', label: 'Unfinished', where: [['status', 'is', 'O'], ['status', 'is', 'I']] }, { id: 'done', label: 'Done', where: [['status', 'is', 'D']] }, { id: 'cancelled', label: 'Cancelled', where: [['status', 'is', 'X']] }], [{ id: 'late', label: 'Late', where: [['late', 'is', 'Y']] }], ARCHIVED] },

  accounts: { title: 'Accounts', right: 'accounts', add: 'accounts.add', sort: 'acctno', key: 'acctno',
    fields: { what: text('Account'), acctno: number('Account no.'), name: text('Name'), type: choice('Type', ACCOUNT_TYPES), changedby: text('Changed by') },
    columns: ['acctno', ['name', { wide: true }], 'type'], search: ['what', 'type'], groups: ['type'],
    filters: [Object.entries(ACCOUNT_TYPES).map(([code, label]) => ({ id: label.toLowerCase(), label, where: [['type', 'is', code]] })), ARCHIVED] },

  entries: { title: 'Journal entries', right: 'entries', add: 'entries.add', sort: '-id',
    fields: { id: number('Entry'), date: date('Date'), descr: text('Description'), source: choice('From', SOURCES), account: number('Account', { only: true }), total: number('Amount', { needs: 'money.books' }), postedby: text('Posted by') },
    columns: ['id', 'date', ['descr', { wide: true }], 'source', ['total', { format: 'money', sum: true }], 'postedby', ['reversedby', { label: '', value: (r) => (r.reversedby ? ['Reversed'] : r.reverses ? ['Reversal'] : null) }]],
    search: ['descr', 'id', 'account', 'source', 'postedby'], dates: ['date'], groups: ['source', 'date', 'postedby'],
    filters: [[{ id: 'manual', label: 'By hand', where: [['source', 'is', 'MANUAL']] }, { id: 'auto', label: 'By Keel', where: [['source', 'isnt', 'MANUAL']] }], [{ id: 'reversed', label: 'Reversed', where: [['reversed', 'is', 'Y']] }, { id: 'reversal', label: 'Reversals', where: [['reversed', 'is', 'R']] }], ARCHIVED] },

  users: { title: 'Users', add: 'admin', mainOnly: true, sort: 'username',
    fields: { username: text('User name'), name: text('Name'), rolenames: text('Roles'), ibmiuser: text('IBM i user'), web: choice('Web password', { Y: 'Set', N: 'Not set' }), active: choice('Active', YES_NO) },
    columns: ['username', ['name', { wide: true }], ['rolenames', { wide: true }], 'ibmiuser', 'web', 'active'],
    search: ['username', 'name', 'rolenames'], groups: ['rolenames', 'active', 'web'],
    filters: [[{ id: 'active', label: 'Active', where: [['active', 'is', 'Y']] }, { id: 'inactive', label: 'Not active', where: [['active', 'is', 'N']] }], [{ id: 'nopw', label: 'No web password', where: [['web', 'is', 'N']] }]] },
  roles: { title: 'Roles', add: 'admin', sort: 'name',
    fields: { name: text('Role'), about: text('What it is for'), active: choice('Active', YES_NO) },
    columns: ['name', ['about', { wide: true }], 'active'], search: ['name', 'about'], groups: ['active'],
    filters: [[{ id: 'active', label: 'Active', where: [['active', 'is', 'Y']] }, { id: 'inactive', label: 'Not active', where: [['active', 'is', 'N']] }]] },
};
