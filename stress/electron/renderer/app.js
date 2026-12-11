'use strict';
// CardioSys renderer. Some button ids are regenerated on every load, like many
// real apps built with UI frameworks, so selectors must not rely on them.
const $ = (id) => document.getElementById(id);
const rid = () => 'btn-' + Math.random().toString(36).slice(2, 9);
const TABS = ['Summary', 'Procedure', 'Haemodynamics', 'Medications', 'Reports'];
let cfg = { fast: false, chaos: 0.2 };
let current = null;      // open procedure record
let currentTab = 'Summary';
let busy = false;

function show(view) {
  for (const v of ['login', 'splash', 'home', 'record']) $('view-' + v).hidden = v !== view;
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// In-page modal: resolves with the label of the button pressed.
function modal(text, buttons) {
  window.cis.log('dialog', { text, kind: 'in-page' });
  return new Promise((resolve) => {
    $('modal-text').textContent = text;
    const box = $('modal-buttons');
    box.innerHTML = '';
    buttons.forEach((label, i) => {
      const b = document.createElement('button');
      b.id = rid();
      b.textContent = label;
      if (i === 0) b.className = 'primary';
      b.addEventListener('click', () => {
        $('modal').hidden = true;
        window.cis.log('dialog_answer', { text, answer: label });
        resolve(label);
      });
      box.appendChild(b);
    });
    $('modal').hidden = false;
    box.firstChild.focus();
  });
}

async function maybeSessionWarning() {
  if (cfg.chaos > 0 && (await window.cis.rand()) < cfg.chaos) {
    await window.cis.message('Session will expire in 5 minutes.', ['OK']);
  }
}

async function doLogin() {
  const ok = await window.cis.login($('user').value.trim(), $('pass').value);
  if (!ok) { $('pass').value = ''; $('pass').focus(); return; }
  $('who').textContent = 'Signed in: ' + $('user').value.trim();
  show('splash');
  document.title = 'CardioSys — Loading';
  const total = cfg.fast ? 300 : 2000 + Math.floor((await window.cis.rand()) * 4000);
  const steps = ['Connecting to procedure database', 'Loading worklists', 'Checking report signatures', 'Starting'];
  const t0 = Date.now();
  while (Date.now() - t0 < total) {
    const f = (Date.now() - t0) / total;
    $('bar-fill').style.width = Math.round(f * 100) + '%';
    $('splash-step').textContent = steps[Math.min(steps.length - 1, Math.floor(f * steps.length))];
    await sleep(50);
  }
  document.title = 'CardioSys — ' + (cfg.build || 'Electron');
  goHome();
}

function goHome() {
  current = null;
  $('proc-input').value = '';
  $('results').querySelector('tbody').innerHTML = '';
  $('results-empty').hidden = false;
  $('open-btn').disabled = true;
  show('home');
  $('proc-input').focus();
}

async function doSearch() {
  const q = $('proc-input').value.trim();
  if (!q) return;
  window.cis.log('search', { proc_no: q });
  const tbody = $('results').querySelector('tbody');
  tbody.innerHTML = '<tr><td colspan="6" class="muted">Searching…</td></tr>';
  await sleep(cfg.fast ? 50 : 300 + Math.floor((await window.cis.rand()) * 900));
  const rec = await window.cis.find(q);
  tbody.innerHTML = '';
  if (!rec) {
    $('results-empty').hidden = false;
    await modal(`No procedure found for ${q}.`, ['OK']);
    $('proc-input').focus();
    return;
  }
  $('results-empty').hidden = true;
  const tr = document.createElement('tr');
  tr.tabIndex = 0;
  for (const k of ['proc_no', 'mrn', 'patient_name', 'procedure', 'proc_date', 'cardiologist']) {
    const td = document.createElement('td');
    td.textContent = rec[k];
    tr.appendChild(td);
  }
  tr.addEventListener('click', () => { tr.classList.add('sel'); $('open-btn').disabled = false; });
  tr.addEventListener('dblclick', () => openRecord(rec));
  tr.addEventListener('keydown', (e) => { if (e.key === 'Enter') openRecord(rec); });
  $('open-btn').onclick = () => openRecord(rec);
  tbody.appendChild(tr);
}

function kv(pairs) {
  return '<table class="kv">' + pairs.map(([k, v]) => `<tr><th>${k}</th><td>${v}</td></tr>`).join('') + '</table>';
}
function esc(s) { return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); }

function openRecord(rec) {
  current = rec;
  window.cis.log('open', { proc_no: rec.proc_no });
  $('b-name').textContent = rec.patient_name;
  $('b-mrn').textContent = rec.mrn;
  $('b-dob').textContent = rec.dob;
  $('b-sex').textContent = rec.sex;
  $('b-proc').textContent = rec.procedure;
  $('b-proc-no').textContent = rec.proc_no;
  const e = {}; for (const k in rec) e[k] = esc(rec[k]);
  $('tab-summary').innerHTML = kv([['Patient', e.patient_name], ['MRN', e.mrn], ['Date of birth', e.dob], ['Sex', e.sex], ['Attending', e.cardiologist]]);
  $('tab-procedure').innerHTML = kv([['Procedure', e.procedure], ['Date', e.proc_date], ['Operator', e.cardiologist],
    ['Contrast volume', rec.missing_field === 'Contrast volume' ? '<i class="missing">not recorded</i>' : '120 mL'],
    ['Access site', rec.missing_field === 'Access site' ? '<i class="missing">not recorded</i>' : 'Right radial'],
    ['Fluoroscopy time', rec.missing_field === 'Fluoroscopy time' ? '<i class="missing">not recorded</i>' : '9.4 min']]);
  $('tab-haemo').innerHTML = kv([['LVEF', e.lvef + ' %'], ['Aortic pressure', e.ao_pressure + ' mmHg'], ['LVEDP', e.lv_edp + ' mmHg'], ['Cardiac output', e.cardiac_output + ' L/min']]);
  $('tab-meds').innerHTML = '<ul class="meds">' + rec.medications.split(';').map((m) => `<li>${esc(m)}</li>`).join('') + '</ul>' +
    kv([['Allergy status', rec.missing_field === 'Allergy status' ? '<i class="missing">not recorded</i>' : 'No known drug allergies']]);
  $('docs').innerHTML = `<tr><td>Catheterisation report</td><td>PDF</td><td>${rec.signed === 'Y' ? 'Signed' : 'Draft'}</td></tr>` +
    '<tr><td>Consent form</td><td>Scan</td><td>Filed</td></tr>';

  // Buttons rebuilt with fresh ids each time a record opens.
  $('tabs').innerHTML = '';
  for (const t of TABS) {
    const b = document.createElement('button');
    b.id = rid();
    b.textContent = t;
    b.className = 'tab';
    b.setAttribute('role', 'tab');
    b.addEventListener('click', () => switchTab(t));
    $('tabs').appendChild(b);
  }
  const home = document.createElement('button');
  home.id = rid();
  home.textContent = '⌂ Home';
  home.addEventListener('click', () => { window.cis.log('home', {}); goHome(); });
  $('banner-actions').innerHTML = '';
  $('banner-actions').appendChild(home);
  const exp = document.createElement('button');
  exp.id = rid();
  exp.className = 'primary';
  exp.textContent = 'Export PDF';
  exp.addEventListener('click', doExport);
  $('export-slot').innerHTML = '';
  $('export-slot').appendChild(exp);

  setTab('Summary');
  show('record');
}

function setTab(t) {
  currentTab = t;
  for (const p of document.querySelectorAll('.tabpanel')) p.hidden = p.dataset.tab !== t;
  for (const b of $('tabs').children) {
    b.classList.toggle('active', b.textContent === t);
    b.setAttribute('aria-selected', String(b.textContent === t));
  }
}

async function switchTab(t) {
  if (busy || t === currentTab) return;
  busy = true;
  try {
    if (t === 'Reports' && currentTab === 'Medications' && current.missing_field) {
      const a = await modal(`Record not filled: ${current.missing_field} is missing. Continue anyway?`, ['Yes', 'No']);
      if (a !== 'Yes') return;
    }
    await maybeSessionWarning();
    window.cis.log('tab', { proc_no: current.proc_no, tab: t });
    setTab(t);
  } finally {
    busy = false;
  }
}

async function doExport() {
  if (busy) return;
  busy = true;
  try {
    if (current.signed !== 'Y') {
      const a = await modal('Unsigned report. Export a draft copy?', ['Yes', 'No']);
      if (a !== 'Yes') return;
    }
    await maybeSessionWarning();
    await window.cis.save(current.proc_no);
  } finally {
    busy = false;
  }
}

window.addEventListener('DOMContentLoaded', async () => {
  cfg = await window.cis.config();
  $('login-btn').addEventListener('click', doLogin);
  $('pass').addEventListener('keydown', (e) => { if (e.key === 'Enter') doLogin(); });
  $('search-btn').addEventListener('click', doSearch);
  $('proc-input').addEventListener('keydown', (e) => { if (e.key === 'Enter') doSearch(); });
  if (!cfg.dataOk) await modal('Procedure data not found. Start with --data <procedures.csv>.', ['OK']);
  $('user').focus();
});
