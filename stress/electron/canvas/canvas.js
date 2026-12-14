'use strict';
// CardioSys drawn on one HTML <canvas> (Electron, started with --canvas). Synthetic data only.
// The same workflow as renderer/app.js, but every view, field, table, tab and in-app warning is
// pixels: the DOM holds one <canvas> and no text, so the page offers a robot nothing to read
// through CDP or UI Automation. Keyboard input is taken by the canvas itself. The session
// warning and Save As stay native (main process), as in the DOM build.
const cv = document.getElementById('screen');
const g = cv.getContext('2d');
const TABS = ['Summary', 'Procedure', 'Haemodynamics', 'Medications', 'Reports'];
const FONT = '"Segoe UI", Arial, sans-serif';
const C = { bar: '#1f4e79', ink: '#1b2733', muted: '#5b6b7b', line: '#b8c4d0', blue: '#1f6fd1', card: '#ffffff', bg: '#eef2f6', band: '#e4ecf5' };

let cfg = { fast: false, chaos: 0.2 };
const st = {
  view: 'login', user: '', fields: { user: '', pass: '', proc: '' }, focus: 'user', selAll: false,
  splash: 0, splashStep: '', status: '', result: null, selected: false,
  current: null, tab: 'Summary', saved: '', modal: null, busy: false,
};
let hits = [];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---- drawing -------------------------------------------------------------------------------
function size() {
  const dpr = window.devicePixelRatio || 1;
  cv.width = Math.round(window.innerWidth * dpr);
  cv.height = Math.round(window.innerHeight * dpr);
  cv.style.width = window.innerWidth + 'px';
  cv.style.height = window.innerHeight + 'px';
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  draw();
}
function text(s, x, y, px, color, weight, font) {
  g.font = `${weight || 'normal'} ${px}px ${font || FONT}`;
  g.fillStyle = color || C.ink;
  g.textBaseline = 'alphabetic';
  g.fillText(s, x, y);
  return g.measureText(s).width;
}
function width(s, px, weight, font) { g.font = `${weight || 'normal'} ${px}px ${font || FONT}`; return g.measureText(s).width; }
function rect(x, y, w, h, fill, stroke, lw) {
  if (fill) { g.fillStyle = fill; g.fillRect(x, y, w, h); }
  if (stroke) { g.strokeStyle = stroke; g.lineWidth = lw || 1; g.strokeRect(x + 0.5, y + 0.5, w - 1, h - 1); }
}
function hit(x, y, w, h, on, dbl) { hits.push({ x, y, w, h, on, dbl }); }
function button(label, x, y, w, h, on, opts) {
  const o = opts || {};
  const fill = o.disabled ? '#dde3ea' : o.primary ? C.blue : '#f7f9fb';
  rect(x, y, w, h, fill, o.primary ? C.blue : C.line);
  const tw = width(label, 16, '600');
  text(label, x + (w - tw) / 2, y + h / 2 + 6, 16, o.disabled ? '#8a97a5' : o.primary ? '#ffffff' : C.ink, '600');
  if (!o.disabled && on) hit(x, y, w, h, on);
}
function field(name, x, y, w, h) {
  const focused = st.focus === name && !st.modal;
  rect(x, y, w, h, '#ffffff', focused ? C.blue : C.line, focused ? 2 : 1);
  const v = name === 'pass' ? '•'.repeat(st.fields.pass.length) : st.fields[name];
  if (focused && st.selAll && v) rect(x + 8, y + 6, width(v, 18) + 4, h - 12, '#b9d4f5');
  const tw = text(v, x + 10, y + h / 2 + 7, 18);
  if (focused) rect(x + 15 + tw, y + 9, 1, h - 18, C.ink);   // the caret, kept clear of the last glyph
  hit(x, y, w, h, () => { st.focus = name; st.selAll = false; draw(); });
}

function draw() {
  hits = [];
  const W = window.innerWidth, H = window.innerHeight;
  rect(0, 0, W, H, C.bg);
  rect(0, 0, W, 44, C.bar);
  const bw = text('♥ CardioSys', 16, 29, 19, '#ffffff', 'bold');
  text('Cardiology Information System · prototype · synthetic data', 30 + bw, 29, 13, '#c9d9ea');
  if (st.user) { const s = 'Signed in: ' + st.user; text(s, W - 24 - width(s, 13), 29, 13, '#ffffff'); }
  ({ login: drawLogin, splash: drawSplash, home: drawHome, record: drawRecord })[st.view](W, H);
  if (st.modal) drawModal(W, H);
}

function drawLogin(W) {
  const x = Math.round(W / 2 - 180), y = 110;
  rect(x, y, 360, 330, C.card, C.line);
  text('Sign in', x + 24, y + 48, 26, C.ink, '600');
  text('User ID', x + 24, y + 90, 16);
  field('user', x + 24, y + 100, 312, 38);
  text('Password', x + 24, y + 166, 16);
  field('pass', x + 24, y + 176, 312, 38);
  button('Log in', x + 24, y + 238, 120, 38, doLogin, { primary: true });
  text('Authorised staff only. Test build.', x + 24, y + 306, 14, C.muted);
}
function drawSplash(W) {
  const x = Math.round(W / 2 - 220), y = 160;
  rect(x, y, 440, 170, C.card, C.line);
  text('Loading CardioSys…', x + 24, y + 48, 22, C.ink, '600');
  rect(x + 24, y + 74, 392, 14, '#dde3ea');
  rect(x + 24, y + 74, Math.round(392 * st.splash), 14, C.blue);
  text(st.splashStep, x + 24, y + 124, 15, C.muted);
}

const COLS = [['Procedure no.', 24, 'proc_no'], ['MRN', 174, 'mrn'], ['Patient', 304, 'patient_name'],
  ['Procedure', 504, 'procedure'], ['Date', 744, 'proc_date'], ['Cardiologist', 874, 'cardiologist']];
function drawHome(W) {
  text('Procedure search', 24, 82, 22, C.ink, '600');
  text('Procedure no.', 24, 128, 16);
  field('proc', 140, 104, 240, 38);
  button('Search', 392, 104, 100, 38, doSearch, { primary: true });
  button('Open', 502, 104, 90, 38, () => openRecord(st.result), { disabled: !st.selected });
  if (st.status) text(st.status, 24, 172, 15, C.muted);
  rect(16, 186, W - 32, 34, '#dbe4ee');
  for (const [h, x] of COLS) text(h, x + 8, 208, 15, C.ink, '600');
  if (st.result) {
    const r = st.result;
    rect(16, 220, W - 32, 34, st.selected ? '#cfe0f6' : '#ffffff', C.line);
    for (const [, x, k] of COLS) text(r[k], x + 8, 243, 15);
    hit(16, 220, W - 32, 34, () => { st.selected = true; draw(); }, () => openRecord(r));
  } else {
    text('Enter a procedure number and press Search.', 24, 252, 15, C.muted);
  }
}

function kv(rows, x, y) {
  rows.forEach(([k, v, missing], i) => {
    const yy = y + i * 36;
    rect(x, yy, 640, 36, i % 2 ? '#f7f9fb' : '#ffffff');
    text(k, x + 12, yy + 24, 16, C.muted, '600');
    text(v, x + 220, yy + 24, 16, missing ? '#b3261e' : C.ink, missing ? 'italic' : 'normal');
  });
  return y + rows.length * 36;
}
function drawRecord(W) {
  const r = st.current;
  rect(0, 44, W, 84, C.band);
  text(`${r.patient_name} · MRN ${r.mrn} · DOB ${r.dob} · ${r.sex}`, 24, 76, 18, C.ink, '600');
  text(`${r.procedure} · ${r.proc_no}`, 24, 108, 16, C.muted);
  button('Home', W - 130, 62, 106, 38, () => { window.cis.log('home', {}); goHome(); });
  let x = 24;
  for (const t of TABS) {
    const w = Math.round(width(t, 16, '600') + 32);
    const on = t === st.tab;
    rect(x, 138, w, 38, on ? '#ffffff' : '#dbe4ee');
    if (on) rect(x, 173, w, 3, C.blue);
    text(t, x + 16, 163, 16, on ? C.blue : C.ink, '600');
    hit(x, 138, w, 38, () => switchTab(t));
    x += w + 4;
  }
  rect(24, 176, W - 48, 420, '#ffffff', C.line);
  const missing = (f, v) => (r.missing_field === f ? ['not recorded', true] : [v, false]);
  const row = (k, f, v) => [k, ...missing(f, v)];
  const y0 = 196;
  if (st.tab === 'Summary') {
    kv([['Patient', r.patient_name], ['MRN', r.mrn], ['Date of birth', r.dob], ['Sex', r.sex], ['Attending', r.cardiologist]], 40, y0);
  } else if (st.tab === 'Procedure') {
    kv([['Procedure', r.procedure], ['Date', r.proc_date], ['Operator', r.cardiologist],
      row('Contrast volume', 'Contrast volume', '120 mL'), row('Access site', 'Access site', 'Right radial'),
      row('Fluoroscopy time', 'Fluoroscopy time', '9.4 min')], 40, y0);
  } else if (st.tab === 'Haemodynamics') {
    kv([['LVEF', r.lvef + ' %'], ['Aortic pressure', r.ao_pressure + ' mmHg'], ['LVEDP', r.lv_edp + ' mmHg'],
      ['Cardiac output', r.cardiac_output + ' L/min']], 40, y0);
  } else if (st.tab === 'Medications') {
    const meds = r.medications.split(';');
    meds.forEach((m, i) => text('• ' + m, 52, y0 + 24 + i * 32, 16));
    kv([row('Allergy status', 'Allergy status', 'No known drug allergies')], 40, y0 + meds.length * 32 + 16);
  } else {
    rect(40, y0, 640, 34, '#dbe4ee');
    [['Document', 52], ['Type', 352], ['Status', 482]].forEach(([h, xx]) => text(h, xx, y0 + 23, 15, C.ink, '600'));
    [['Catheterisation report', 'PDF', r.signed === 'Y' ? 'Signed' : 'Draft'], ['Consent form', 'Scan', 'Filed']].forEach((d, i) => {
      rect(40, y0 + 34 + i * 34, 640, 34, '#ffffff', C.line);
      [52, 352, 482].forEach((xx, j) => text(d[j], xx, y0 + 57 + i * 34, 15));
    });
    button('Export PDF', 40, y0 + 124, 140, 38, doExport, { primary: true });
    if (st.saved) text('Saved ' + st.saved, 40, y0 + 196, 15, C.muted);
  }
}

function wrap(s, px, maxW) {
  const out = []; let line = '';
  for (const w of s.split(' ')) {
    const t = line ? line + ' ' + w : w;
    if (width(t, px) > maxW && line) { out.push(line); line = w; } else line = t;
  }
  if (line) out.push(line);
  return out;
}
function drawModal(W, H) {
  hits = [];   // the modal takes every click
  g.fillStyle = 'rgba(20, 30, 40, 0.35)';
  g.fillRect(0, 0, W, H);
  const m = st.modal, bw = 480, bh = 200, x = Math.round((W - bw) / 2), y = Math.round((H - bh) / 2);
  rect(x, y, bw, bh, '#ffffff', '#7f8fa0');
  rect(x, y, bw, 36, C.bar);
  text('CardioSys', x + 16, y + 24, 15, '#ffffff', '600');
  wrap(m.text, 17, bw - 48).forEach((l, i) => text(l, x + 24, y + 72 + i * 26, 17));
  let bx = x + bw - 24;
  for (let i = m.buttons.length - 1; i >= 0; i--) {
    bx -= 96;
    const label = m.buttons[i];
    button(label, bx, y + bh - 56, 90, 38, () => closeModal(label), { primary: i === 0 });
    bx -= 10;
  }
}

// ---- in-canvas warning ---------------------------------------------------------------------
function modal(textS, buttons) {
  window.cis.log('dialog', { text: textS, kind: 'in-canvas' });
  return new Promise((resolve) => { st.modal = { text: textS, buttons, resolve }; draw(); });
}
function closeModal(label) {
  const m = st.modal;
  st.modal = null;
  window.cis.log('dialog_answer', { text: m.text, answer: label });
  draw();
  m.resolve(label);
}

// ---- workflow (as renderer/app.js) ---------------------------------------------------------
async function maybeSessionWarning() {
  if (cfg.chaos > 0 && (await window.cis.rand()) < cfg.chaos) await window.cis.message('Session will expire in 5 minutes.', ['OK']);
}
async function doLogin() {
  if (st.busy) return;
  st.busy = true;
  try {
    const user = st.fields.user.trim();
    const ok = await window.cis.login(user, st.fields.pass);
    if (!ok) { st.fields.pass = ''; st.focus = 'pass'; draw(); return; }
    st.user = user;
    st.view = 'splash';
    document.title = 'CardioSys — Loading';
    const total = cfg.fast ? 300 : 2000 + Math.floor((await window.cis.rand()) * 4000);
    const steps = ['Connecting to procedure database', 'Loading worklists', 'Checking report signatures', 'Starting'];
    const t0 = Date.now();
    while (Date.now() - t0 < total) {
      st.splash = (Date.now() - t0) / total;
      st.splashStep = steps[Math.min(steps.length - 1, Math.floor(st.splash * steps.length))];
      draw();
      await sleep(50);
    }
    document.title = 'CardioSys — Canvas';
    goHome();
  } finally {
    st.busy = false;
  }
}
function goHome() {
  Object.assign(st, { view: 'home', current: null, result: null, selected: false, status: '', saved: '', focus: 'proc', selAll: false });
  st.fields.proc = '';
  draw();
}
async function doSearch() {
  const q = st.fields.proc.trim();
  if (!q || st.busy) return;
  st.busy = true;
  try {
    window.cis.log('search', { proc_no: q });
    Object.assign(st, { result: null, selected: false, status: 'Searching…' });
    draw();
    await sleep(cfg.fast ? 50 : 300 + Math.floor((await window.cis.rand()) * 900));
    const rec = await window.cis.find(q);
    st.status = '';
    if (!rec) {
      draw();
      await modal(`No procedure found for ${q}.`, ['OK']);
      st.focus = 'proc';
      draw();
      return;
    }
    st.result = rec;
    st.status = 'Found 1 record. Select it, then Open.';
    draw();
  } finally {
    st.busy = false;
  }
}
function openRecord(rec) {
  if (!rec || st.busy) return;
  window.cis.log('open', { proc_no: rec.proc_no });
  Object.assign(st, { current: rec, tab: 'Summary', view: 'record', focus: null, saved: '' });
  draw();
}
async function switchTab(t) {
  if (st.busy || t === st.tab) return;
  st.busy = true;
  try {
    const r = st.current;
    if (t === 'Reports' && st.tab === 'Medications' && r.missing_field) {
      const a = await modal(`Record not filled: ${r.missing_field} is missing. Continue anyway?`, ['Yes', 'No']);
      if (a !== 'Yes') return;
    }
    await maybeSessionWarning();
    window.cis.log('tab', { proc_no: r.proc_no, tab: t });
    st.tab = t;
    draw();
  } finally {
    st.busy = false;
  }
}
async function doExport() {
  if (st.busy) return;
  st.busy = true;
  try {
    if (st.current.signed !== 'Y') {
      const a = await modal('Unsigned report. Export a draft copy?', ['Yes', 'No']);
      if (a !== 'Yes') return;
    }
    await maybeSessionWarning();
    const p = await window.cis.save(st.current.proc_no);
    if (p) { st.saved = p.split(/[\\/]/).pop(); draw(); }
  } finally {
    st.busy = false;
  }
}

// ---- input ---------------------------------------------------------------------------------
function at(e) { return hits.slice().reverse().find((h) => e.offsetX >= h.x && e.offsetX < h.x + h.w && e.offsetY >= h.y && e.offsetY < h.y + h.h); }
cv.addEventListener('click', (e) => { cv.focus(); const h = at(e); if (h && h.on) h.on(); });
cv.addEventListener('dblclick', (e) => { const h = at(e); if (h && h.dbl) h.dbl(); });

const FIELDS = { login: ['user', 'pass'], home: ['proc'] };
function insert(ch) {
  const f = st.focus;
  if (!f || st.modal || !(FIELDS[st.view] || []).includes(f)) return;
  if (st.selAll) { st.fields[f] = ''; st.selAll = false; }
  if (st.fields[f].length < 40) st.fields[f] += ch;
  draw();
}
cv.addEventListener('keydown', (e) => {
  if (st.modal) {
    if (e.key === 'Enter') { e.preventDefault(); closeModal(st.modal.buttons[0]); }
    else if (e.key === 'Escape') { e.preventDefault(); closeModal(st.modal.buttons[st.modal.buttons.length - 1]); }
    return;
  }
  const f = st.focus, list = FIELDS[st.view] || [];
  if (e.key === 'Tab' && list.length) {
    e.preventDefault();
    st.focus = list[(list.indexOf(f) + (e.shiftKey ? list.length - 1 : 1)) % list.length];
    st.selAll = false;
    draw();
  } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'a') {
    e.preventDefault();
    if (list.includes(f)) { st.selAll = true; draw(); }
  } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'c') {
    // Copy the focused field, as an <input> would; a password field copies nothing.
    e.preventDefault();
    if (list.includes(f) && f !== 'pass') navigator.clipboard.writeText(st.fields[f]).catch(() => {});
  } else if (e.key === 'Backspace' || e.key === 'Delete') {
    e.preventDefault();
    if (!list.includes(f)) return;
    st.fields[f] = st.selAll ? '' : e.key === 'Backspace' ? st.fields[f].slice(0, -1) : st.fields[f];
    st.selAll = false;
    draw();
  } else if (e.key === 'Enter') {
    e.preventDefault();
    if (st.view === 'login') doLogin();
    else if (st.view === 'home') { if (st.selected) openRecord(st.result); else doSearch(); }
  } else if (e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey) {
    e.preventDefault();   // also stops the keypress below
    insert(e.key);
  }
});
// Unicode keystrokes (VK_PACKET) can reach the page as a keypress only.
cv.addEventListener('keypress', (e) => { if (e.key.length === 1 && e.charCode >= 32) { e.preventDefault(); insert(e.key); } });

window.addEventListener('resize', size);
window.addEventListener('DOMContentLoaded', async () => {
  cfg = await window.cis.config();
  size();
  cv.focus();
  if (!cfg.dataOk) await modal('Procedure data not found. Start with --data <procedures.csv>.', ['OK']);
});
