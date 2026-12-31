// Notes on a record, with what was changed on it, and the bell for the
// notes you were told about. No mail is sent: it all stays in Keel.

import { me, h, icon, dropdown, get, post, call, can, page, ApiError } from './ui.js';

// The pages that have notes, with what the API calls that kind of record
const KINDS = {
  customers: 'customers', vendors: 'vendors', items: 'items', orders: 'orders', shipments: 'shipments', invoices: 'invoices',
  'purchase-orders': 'pos', receipts: 'receipts', bills: 'bills', 'work-orders': 'work', accounts: 'accounts', entries: 'entries',
};

const at = (time) => new Date(time);
const TIME = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' });
const DAY = new Intl.DateTimeFormat(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
function when(time) {
  const then = at(time);
  const days = Math.round((new Date().setHours(0, 0, 0, 0) - new Date(then).setHours(0, 0, 0, 0)) / 864e5);
  const day = days === 0 ? 'Today' : days === 1 ? 'Yesterday' : DAY.format(then);
  return h('time', { datetime: time, title: then.toLocaleString() }, `${day}, ${TIME.format(then)}`);
}
const initials = (name) => name.split(/\s+/).filter(Boolean).slice(0, 2).map((word) => [...word][0].toUpperCase()).join('');
const face = (name) => h('span', { class: 'initials', 'aria-hidden': 'true' }, initials(name));

// ---- Under a record ---------------------------------------------

// What was typed and not posted, to find it again when you come back
const drafts = new Map();
let withChanges = true;

export function notesFor(name, id) {
  if (!Object.hasOwn(KINDS, name) || !/^\d+$/.test(id || '')) return null;
  const path = `/${name}/${id}/notes`;
  const feed = h('div', { class: 'feed' }, h('p', { class: 'muted' }, 'Loading…'));
  const problem = h('div', { class: 'problem' });
  let found = { rows: [], more: false };

  const failed = (error) => {
    if (!(error instanceof ApiError)) console.error(error);
    problem.replaceChildren(h('p', { class: 'note bad', role: 'alert' }, error instanceof ApiError ? error.message : 'Something went wrong.'));
  };
  const load = async () => { try { found = await get(path); draw(); } catch (error) { feed.replaceChildren(); failed(error); } };

  async function remove(note) {
    // eslint-disable-next-line no-alert
    if (!confirm('Remove this note?')) return;
    problem.replaceChildren();
    try { await call('DELETE', `/notes/${note.id}`); await load(); bell.look(); } catch (error) { failed(error); }
  }

  function draw() {
    const blocks = [];
    for (const row of found.rows) {
      if (row.type === 'note') { blocks.push([row]); continue; }
      if (!withChanges) continue;
      // What one person changed at about the same time goes together
      const last = blocks.at(-1);
      if (last && last[0].type === 'change' && last[0].username === row.username && at(last[0].at) - at(row.at) < 6e4) last.push(row);
      else blocks.push([row]);
    }
    feed.replaceChildren(...blocks.map((rows) => {
      const [one] = rows;
      const head = h('div', { class: 'by' }, h('b', {}, one.name), when(one.at),
        one.type === 'note' && (one.mine || can('admin')) && can('notes.write') && h('button', { type: 'button', class: 'plain', 'aria-label': 'Remove this note', title: 'Remove this note', onclick: () => remove(one) }, '✕'));
      return h('article', { class: one.type === 'note' ? 'remark' : 'change' }, face(one.name), h('div', {}, head,
        one.type === 'note' ? [h('p', { class: 'said' }, one.text), one.told && h('p', { class: 'told' }, icon('bell'), `Told ${one.told}`)]
          : h('ul', {}, rows.map((row) => h('li', {}, row.text)))));
    }), ...(blocks.length ? [] : [h('p', { class: 'muted' }, 'No notes yet.')]),
    ...(found.more ? [h('p', { class: 'muted' }, 'Older ones aren\'t shown.')] : []));
  }

  const changes = h('label', { class: 'inline' }, h('input', { type: 'checkbox', checked: withChanges, onchange: (e) => { withChanges = e.target.checked; draw(); } }), 'Show changes');
  load();
  return h('section', { class: 'notes', 'aria-label': 'Notes' }, h('div', { class: 'notehead' }, h('h2', {}, 'Notes'), changes),
    can('notes.write') && writer(name, id, path, (now) => { found = now; problem.replaceChildren(); draw(); }), problem, feed);
}

// The box to write one. @ and part of a name chooses who to tell
function writer(name, id, path, posted) {
  const key = [me.username, me.company.id, name, id].join('/');
  const draft = drafts.get(key) || { text: '', tell: [] };
  let people = null;
  let shown = [];
  let marked = 0;
  const everyone = async () => { people ||= get('/people', { about: KINDS[name] }).catch((error) => { people = null; throw error; }); return people; };

  const list = h('ul', { role: 'listbox', id: 'whototell', hidden: true });
  const chips = h('div', { class: 'chips' });
  const problem = h('div', { class: 'problem' });
  const go = h('button', { type: 'submit', class: 'main' }, 'Post the note');
  const text = h('textarea', {
    rows: 2, maxlength: 2000, 'aria-label': 'Write a note', placeholder: 'Write a note. Type @ to tell someone.', 'aria-controls': 'whototell', value: draft.text,
    oninput: () => { keep(); suggest(); }, onclick: suggest, onblur: close,
    onkeydown: (e) => {
      if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); node.requestSubmit(); return; }
      if (list.hidden) return;
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); mark((marked + (e.key === 'ArrowDown' ? 1 : shown.length - 1)) % shown.length); }
      else if (e.key === 'Enter' || e.key === 'Tab') { e.preventDefault(); take(shown[marked]); }
      else if (e.key === 'Escape') { e.preventDefault(); close(); }
    },
  });
  const keep = () => {
    draft.text = text.value;
    if (draft.text || draft.tell.length) drafts.set(key, draft); else drafts.delete(key);
  };
  const being = () => /(^|\s)@([^\s@]*)$/.exec(text.value.slice(0, text.selectionStart));

  function mark(n) {
    marked = n;
    [...list.children].forEach((li, i) => li.setAttribute('aria-selected', String(i === n)));
    list.children[n]?.scrollIntoView({ block: 'nearest' });
  }
  function close() { list.hidden = true; }
  async function suggest() {
    if (!being()) { close(); return; }
    let all;
    try { all = await everyone(); } catch { return; }
    const now = being();
    if (!now || document.activeElement !== text) { close(); return; }
    const part = now[2].toLowerCase();
    shown = all.filter((p) => p.username.toLowerCase().startsWith(part) || p.name.toLowerCase().split(/\s+/).some((word) => word.startsWith(part))).slice(0, 8);
    list.replaceChildren(...shown.map((p) => h('li', { role: 'option', onmousedown: (e) => { e.preventDefault(); take(p); } }, p.name, h('small', {}, p.username))));
    list.hidden = !shown.length;
    mark(0);
  }
  function take(person) {
    const now = being();
    if (now) {
      const end = text.selectionStart;
      text.setRangeText(`@${person.name} `, end - now[2].length - 1, end, 'end');
    }
    tell(person);
    close();
    text.focus();
  }
  function tell(person) {
    if (!draft.tell.some((p) => p.username === person.username)) draft.tell.push({ username: person.username, name: person.name });
    keep();
    drawChips();
  }
  function drawChips() {
    chips.replaceChildren(...(draft.tell.length ? [h('span', { class: 'muted' }, 'Tells')] : []), ...draft.tell.map((p) => h('span', { class: 'chip' }, h('span', {}, p.name),
      h('button', { type: 'button', 'aria-label': `Don't tell ${p.name}`, onclick: () => { draft.tell = draft.tell.filter((one) => one !== p); keep(); drawChips(); text.focus(); } }, '✕'))));
  }
  const choose = dropdown([icon('user'), 'Tell someone'], (closeMenu) => {
    const box = h('div', { class: 'people' }, h('p', { class: 'muted' }, 'Loading…'));
    everyone().then((all) => box.replaceChildren(...all.map((p) => h('button', { type: 'button', onclick: () => { tell(p); closeMenu(); text.focus(); } }, p.name, h('small', {}, p.username)))),
      (error) => box.replaceChildren(h('p', { class: 'muted' }, error.message)));
    return box;
  });

  const node = h('form', {
    class: 'writer', novalidate: true,
    onsubmit: async (e) => {
      e.preventDefault();
      if (go.disabled) return;
      go.disabled = true;
      problem.replaceChildren();
      try {
        const now = await post(path, { text: text.value, tell: draft.tell.map((p) => p.username) });
        drafts.delete(key);
        draft.tell = [];
        draft.text = text.value = '';
        drawChips();
        posted(now);
        bell.look();
      } catch (error) {
        if (!(error instanceof ApiError)) throw error;
        problem.replaceChildren(h('p', { class: 'note bad', role: 'alert' }, error.message));
        text.focus();
      } finally { go.disabled = false; }
    },
  }, problem, h('div', { class: 'box' }, text, list), chips, h('div', { class: 'acts' }, go, choose));
  drawChips();
  return node;
}

// ---- The bell ---------------------------------------------------

export const bell = { count: 0, others: [], enter: () => {}, badge: null, look };

function paint() {
  if (!bell.badge) return;
  const all = bell.count + bell.others.reduce((sum, one) => sum + one.count, 0);
  bell.badge.textContent = all > 99 ? '99+' : String(all);
  bell.badge.hidden = !all;
  const text = all ? `Notes for you, ${all} new` : 'Notes for you';
  const button = bell.badge.closest('button');
  button?.setAttribute('aria-label', text);
  button?.setAttribute('title', text);
}
async function look() {
  if (!me) return;
  const { company } = me;
  try {
    const now = await get('/inbox/count');
    if (me?.company !== company) return;
    bell.count = now.count;
    bell.others = now.others || [];
    paint();
  } catch { /* the next look may do better */ }
}
setInterval(() => { if (me && !document.hidden && !document.body.classList.contains('dirty')) look(); }, 120_000);

export function bellButton() {
  let all = '';
  bell.badge = h('span', { class: 'badge', hidden: true });
  const fill = () => {
    const box = h('div', { class: 'inbox' }, h('p', { class: 'muted' }, 'Loading…'));
    get('/inbox', { all }).then(({ count, rows }) => {
      bell.count = count;
      paint();
      const seen = async (id) => { bell.count = (await post('/inbox/seen', id ? { id } : {})).count; paint(); };
      box.replaceChildren(
        h('div', { class: 'inboxhead' }, h('b', {}, all ? 'All notes for you' : 'New notes for you'),
          h('button', { type: 'button', class: 'plain', onclick: () => { all = all ? '' : 'Y'; menu.refresh(); } }, all ? 'Only new ones' : 'Older ones too'),
          count > 0 && h('button', { type: 'button', class: 'plain', onclick: () => seen().then(() => menu.refresh(), () => {}) }, 'Mark all as seen')),
        ...rows.map((n) => {
          const to = `#${n.path}/${n.recid}`;
          return h('a', { href: to, class: n.seen === 'N' ? 'new' : undefined, onclick: () => { if (n.seen === 'N') seen(n.id).catch(() => {}); if (location.hash === to) page.render(); } },
            face(n.name), h('span', {}, h('span', { class: 'by' }, h('b', {}, n.name), when(n.at)), h('span', { class: 'on' }, n.title), h('span', { class: 'said' }, n.text)));
        }),
        ...(rows.length ? [] : [h('p', { class: 'muted' }, all ? 'Nobody has told you about a note yet.' : 'Nothing new.')]),
        ...bell.others.map((one) => h('button', { type: 'button', 'data-closes': true, class: 'elsewhere', onclick: () => bell.enter(one.id) }, `${one.count} new in ${one.name}`)));
    }, (error) => box.replaceChildren(h('p', { class: 'muted' }, error.message)));
    return box;
  };
  const menu = dropdown([icon('bell'), bell.badge], fill, { name: 'Notes for you', cls: 'bell', wide: true });
  paint();
  look();
  return menu;
}
