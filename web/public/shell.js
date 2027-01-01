// What is around every page: the apps, their menus, where you are, and the
// standard form that shows one record.

import { me, setMe, root, page, h, icon, dropdown, get, put, post, can, mayOpen, money, form, dialog, ApiError } from './ui.js';
import { APPS, VIEWS } from './views.js';
import { notesFor, bell, bellButton } from './notes.js';

// ---- Going places -----------------------------------------------

let flash = null;          // a message for the next page
export const say = (text, tone = 'good') => { flash = { text, tone }; };
export const go = (hash) => { setDirty(false); if (location.hash === hash) page.render(); else location.hash = hash; };
export const link = (text, to, main) => mayOpen(to) && h('a', { class: `button ${main ? 'main' : ''}`, href: to }, text);
export const act = (text, onclick, main) => h('button', { type: 'button', class: main ? 'main' : undefined, onclick }, text);
// A question before something that can't be undone
export const ask = (title, about, button, path, then) => dialog(title, {
  about, fields: [], button, save: async () => { const out = await post(path); then(out); },
});

export function oops(error) {
  if (!me) return;
  if (!(error instanceof ApiError)) console.error(error);
  say(error instanceof ApiError ? error.message : 'Something went wrong on this page.', 'bad');
  setDirty(false);
  show('Keel', link('All apps', '#/home'));
}

// Something typed that isn't saved yet
export let dirty = false;
export function setDirty(on) {
  dirty = on;
  document.body.classList.toggle('dirty', on);
}

// The way here, for the links before the title
let trail = [];
const pathOf = (hash) => hash.split('?')[0];
function walked(title) {
  const hash = location.hash;
  const [, name, id] = pathOf(hash).split('/');
  while (trail.length && /\/(new|pick)$/.test(pathOf(trail.at(-1).hash))) trail.pop();
  const at = trail.findIndex((step) => pathOf(step.hash) === pathOf(hash));
  if (at >= 0) trail = trail.slice(0, at);
  if (!trail.length && id && VIEWS[name]) trail.push({ title: VIEWS[name].title, hash: `#/${name}` });
  trail = [...trail, { title, hash }].slice(-5);
  return trail.slice(0, -1);
}
// The address changed, but the page is still the same one
export function stay(hash) {
  history.replaceState(null, '', hash);
  if (trail.length) trail.at(-1).hash = hash;
}

// ---- Apps and menus ---------------------------------------------

const allowed = (to) => mayOpen(`#/${to}`);
export function myApps() {
  return APPS.map((app) => ({ ...app, menus: app.menus.map(([name, to]) =>
    (Array.isArray(to) ? [name, to.filter(([, one]) => allowed(one))] : [name, allowed(to) ? to : []])).filter(([, to]) => to.length) }))
    .filter((app) => app.menus.length);
}
const places = (app) => app.menus.flatMap(([, to]) => (Array.isArray(to) ? to.map(([, one]) => one) : [to]));
const firstOf = (app) => `#/${places(app)[0]}`;

// A page can be in more than one app. Then it is the one you came from
let current = sessionStorage.getItem('keel.app');
function appHere(name) {
  const has = (app) => places(app).some((to) => to.split('?')[0] === name);
  const mine = myApps();
  const app = mine.find((one) => one.id === current && has(one)) || mine.find(has);
  if (app) sessionStorage.setItem('keel.app', current = app.id);
  return app;
}
const choose = (id) => () => { sessionStorage.setItem('keel.app', current = id); trail = []; };

function menuLink(text, to) {
  const href = `#/${to}`;
  return h('a', { href, onclick: () => { trail = []; if (location.hash === href) page.render(); }, 'aria-current': location.hash === href && 'page' }, text);
}

function bar(name) {
  const app = appHere(name);
  return h('header', { class: 'bar' },
    h('a', { class: 'apps', href: '#/home', 'aria-label': 'All apps', title: 'All apps' }, app ? icon('grid') : h('img', { src: '/keel.svg', alt: '' })),
    app ? h('a', { class: 'app', href: firstOf(app), onclick: () => { trail = []; } }, app.name) : h('span', { class: 'app' }, 'Keel'),
    h('nav', { 'aria-label': 'Main' }, app && app.menus.length > 1 && app.menus.map(([text, to]) => (Array.isArray(to)
      ? dropdown([text], () => to.map(([one, where]) => menuLink(one, where)))
      : menuLink(text, to)))),
    h('div', { class: 'who' },
      bellButton(),
      me.companies.length > 1 ? dropdown([me.company.name || 'Company', icon('down')], () => me.companies.map((c) => h('button', {
        type: 'button', 'data-closes': true, class: c.id === me.company.id ? 'on' : undefined, onclick: () => enter(c.id) }, c.name)), { name: 'Change company', cls: 'company' })
        : me.company.name && h('span', { class: 'company' }, me.company.name),
      dropdown([icon('user'), h('span', {}, me.name)], () => [h('a', { href: '#/account' }, 'My account'), h('button', { type: 'button', 'data-closes': true, onclick: chooseTheme }, 'Theme'), h('button', { type: 'button', 'data-closes': true, onclick: () => page.signOut() }, 'Sign out')], { name: `Signed in as ${me.name}` })));
}

// Kept in this browser, and put on at once. See theme.js
function chooseTheme() {
  const { names, chosen, wear } = window.keelTheme;
  const sample = (id) => h('span', { class: 'sample', 'aria-hidden': 'true' },
    (id === 'system' ? ['light', 'dark'] : [id]).map((one) => h('span', { 'data-theme': one }, h('i'))));
  const box = h('dialog', { class: 'wide', 'aria-label': 'Theme', onclose: () => box.remove() },
    h('h2', {}, 'Theme'), h('p', { class: 'muted' }, 'For you in this browser only.'),
    h('fieldset', { class: 'themes', 'aria-label': 'Theme' }, Object.entries(names).map(([id, name]) => h('label', {}, sample(id),
      h('span', {}, h('input', { type: 'radio', name: 'theme', value: id, checked: id === chosen(), autofocus: id === chosen(), onchange: () => wear(id) }), name)))),
    h('div', { class: 'buttons' }, h('button', { type: 'button', class: 'main', onclick: () => box.close() }, 'Done')));
  document.body.append(box);
  box.showModal();
}

bell.enter = (company) => enter(company);
async function enter(company) {
  if (company === me.company.id || !mayLeave()) return;
  try {
    await put('/session', { company });
    setMe(await get('/session'));
    bell.count = 0;
    bell.others = [];
    trail = [];
    history.replaceState(null, '', '#/home');
    page.render();
  } catch (error) { oops(error); }
}

export const mayLeave = () => {
  // eslint-disable-next-line no-alert
  if (dirty && !confirm('Leave without saving your changes?')) return false;
  setDirty(false);
  return true;
};

// The first page: an icon for each app
export function appsPage() {
  document.title = 'Keel';
  trail = [];
  const mine = myApps();
  root.replaceChildren(bar('home'), h('main', { class: 'home' },
    h('h1', { class: 'unseen' }, 'Apps'), told(),
    h('div', { class: 'launcher' }, mine.map((app) => h('a', { href: firstOf(app), onclick: choose(app.id) },
      h('span', { class: `face ${app.tone}` }, icon(app.id)), app.name))),
    mine.length < 2 && h('p', { class: 'muted' }, 'You have no roles that show more yet. Ask a Keel administrator.')));
}

function told() {
  const note = flash && h('p', { class: `note ${flash.tone}`, role: 'status' }, flash.text);
  flash = null;
  return note;
}

// ---- A page -----------------------------------------------------

// Around is only buttons, or { left, menu, center, right }. Menu is what
// goes under the three dots
export function show(title, around, ...content) {
  const parts = around && !around.nodeType && !Array.isArray(around) ? around : { left: around };
  const name = location.hash.split(/[/?]/)[1] || 'home';
  const before = walked(title);
  const menu = [parts.menu].flat(3).filter(Boolean);
  document.title = `${title} – Keel`;
  root.replaceChildren(bar(name), h('main', {},
    h('div', { class: 'panel' },
      h('div', { class: 'where' }, parts.left && h('div', { class: 'acts' }, parts.left),
        h('div', { class: 'crumbs' }, before.length > 0 && h('div', {}, before.map((step) => h('a', { href: step.hash }, step.title))),
          h('div', { class: 'here' }, h('h1', {}, title), menu.length > 0 && dropdown(icon('gear'), () => menu, { name: 'More actions', cls: 'gear' })))),
      parts.center && h('div', { class: 'center' }, parts.center),
      parts.right && h('div', { class: 'right' }, parts.right)),
    told(), content));
  // Taking away a field with the cursor in it can report one more change
  setDirty(false);
}

// ---- One record -------------------------------------------------

// The records that were in the list, to go to the one before or after
let walk = { name: '', ids: [] };
export const setWalk = (name, ids) => { walk = { name, ids }; };
function walker(name, id) {
  const at = walk.name === name ? walk.ids.indexOf(String(id)) : -1;
  if (at < 0 || walk.ids.length < 2) return null;
  const to = (n, text, picture) => h('a', { class: 'button', href: `#/${name}/${walk.ids.at(n % walk.ids.length)}`, 'aria-label': text, title: text, onclick: () => { if (!dirty) trail.pop(); } }, icon(picture));
  return h('div', { class: 'pager' }, h('span', {}, `${at + 1} / ${walk.ids.length}`), to(at - 1, 'The one before', 'left'), to(at + 1, 'The next one', 'right'));
}

// How many there are of something that goes with a record, as a button
export function stat(label, list, where, query, sum) {
  const href = `#/${list}?${query}`;
  if (!mayOpen(href)) return null;
  const n = h('b', {}, '…');
  get(`/lists/${list}`, { where: JSON.stringify(where), most: '1' })
    .then((r) => { n.textContent = sum && r.sums[sum] !== undefined ? money(r.sums[sum]) : r.count; }).catch(() => { n.textContent = '–'; });
  return h('a', { class: 'stat', href }, n, label);
}
export const figure = (label, value) => value !== undefined && h('div', { class: 'stat' }, h('b', {}, value), label);

let tabIds = 0;
function tabbed(list) {
  list = list.filter(Boolean);
  if (!list.length) return null;
  const set = (tabIds += 1);
  const tabs = list.map(([name], i) => h('button', { type: 'button', role: 'tab', id: `tab${set}-${i}`, 'aria-controls': `panel${set}-${i}`, onclick: () => open(i), onkeydown: (e) => {
    const to = { ArrowRight: i + 1, ArrowLeft: i - 1 }[e.key];
    if (to !== undefined && tabs[to]) { open(to); tabs[to].focus(); }
  } }, name));
  const panels = list.map(([, content], i) => {
    const node = h('div', { role: 'tabpanel', id: `panel${set}-${i}`, 'aria-labelledby': `tab${set}-${i}` }, content);
    node.open = () => open(i);
    return node;
  });
  function open(n) {
    tabs.forEach((t, i) => { t.setAttribute('aria-selected', String(i === n)); t.tabIndex = i === n ? 0 : -1; });
    panels.forEach((p, i) => { p.hidden = i !== n; });
  }
  open(0);
  return h('div', { class: 'tabs' }, h('div', { role: 'tablist' }, tabs), panels);
}

const pairs = (list) => h('dl', {}, list.filter((one) => one && one[1] !== undefined).map(([name, value]) =>
  h('div', {}, h('dt', {}, name), h('dd', {}, value === '' || value === null ? '–' : value))));

// The standard form. O has
// kind:    what it is, over the big title
// actions: buttons for what can be done with it now
// menu:    what is done less often, such as archiving
// stages, stage: the steps it goes through, { code: name }, and where it is
// ribbon:  [text, tone] across the corner
// stats:   buttons at the top for what goes with it
// groups:  one or two lists of [name, value]
// edit:    { fields, values, save, isNew } when it can be changed here
// tabs:    [name, content]
// foot:    a last line
// Under it come the notes on the record, if it is of a kind that has them
export function sheet(title, o) {
  const [, name, id] = pathOf(location.hash).split('/');
  const save = h('button', { type: 'submit', class: 'main', form: 'record' }, 'Save');
  const saving = o.edit && h('div', { class: `saving ${o.edit.isNew ? 'always' : ''}` }, save,
    act('Discard', () => { setDirty(false); if (o.edit.isNew) history.back(); else page.render(); }));
  // A step it isn't usually in, such as cancelled, only shows when it is
  const steps = o.stages && Object.entries(o.stages).filter(([code]) => code === o.stage || !(o.rare || '').includes(code));
  const actions = [o.actions].flat(3).filter(Boolean);
  const groups = o.groups && h('div', { class: 'groups' }, o.groups.filter(Boolean).map(pairs));
  const tabs = tabbed(o.tabs || []);
  let inside = [groups, tabs];
  if (o.edit) {
    const node = form({ ...o.edit, before: groups, more: tabs || [], outside: save, save: async (values) => { await o.edit.save(values); } });
    node.id = 'record';
    for (const what of ['input', 'change']) node.addEventListener(what, () => setDirty(true));
    inside = node;
  }
  // A number alone says too little in the links and the browser's tab
  show(/^\d+$/.test(title) ? `${o.kind} ${title}` : title, { left: saving, menu: o.menu, right: !o.edit?.isNew && walker(name, id) },
    (actions.length > 0 || steps) && h('div', { class: 'statusbar' }, h('div', { class: 'acts' }, actions),
      steps && h('ol', { class: 'stages', 'aria-label': 'Status' }, steps.map(([code, text]) => h('li', { 'aria-current': code === o.stage && 'step' }, text)))),
    o.note && h('p', { class: 'note' }, o.note),
    h('div', { class: 'sheet' },
      o.ribbon && h('div', { class: `ribbon ${o.ribbon[1] || ''}` }, h('span', {}, o.ribbon[0])),
      o.stats?.some(Boolean) && h('div', { class: 'stats' }, o.stats),
      h('div', { class: 'titles' }, o.kind && h('span', {}, o.kind), h('h2', {}, o.heading || title)),
      inside),
    o.foot && h('p', { class: 'muted foot' }, o.foot),
    notesFor(name, id));
}
export { can };
