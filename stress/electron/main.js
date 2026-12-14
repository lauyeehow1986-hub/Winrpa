// CardioSys (Electron) — test target for winrpa. Synthetic data only.
'use strict';
const { app, BrowserWindow, dialog, ipcMain } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');

function argValue(name, fallback) {
  const i = process.argv.indexOf(name);
  return i >= 0 && i + 1 < process.argv.length ? process.argv[i + 1] : fallback;
}

function findData() {
  let dir = __dirname;
  for (let i = 0; i < 6; i++) {
    for (const rel of ['data/procedures.csv', 'stress/data/procedures.csv']) {
      const p = path.join(dir, rel);
      if (fs.existsSync(p)) return p;
    }
    dir = path.dirname(dir);
  }
  return null;
}

const opts = {
  chaos: Math.min(1, Math.max(0, parseFloat(argValue('--chaos', '0.2')) || 0)),
  seed: parseInt(argValue('--seed', String(Date.now() % 2147483647)), 10),
  data: argValue('--data', findData()),
  fast: process.argv.includes('--fast'),
  // --canvas: the same app drawn on one HTML <canvas> (canvas/), with its own event log.
  canvas: process.argv.includes('--canvas'),
};
const kind = opts.canvas ? 'canvas' : 'electron';

// mulberry32: small seeded PRNG so a run can be replayed with --seed.
let rngState = opts.seed >>> 0;
function rand() {
  rngState = (rngState + 0x6d2b79f5) >>> 0;
  let t = rngState;
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}

function loadProcedures(file) {
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/).filter(Boolean);
  const head = lines.shift().split(',');
  return lines.map((l) => {
    const cells = l.split(',');
    const row = {};
    head.forEach((h, i) => { row[h] = cells[i] || ''; });
    return row;
  });
}
const procedures = opts.data ? loadProcedures(opts.data) : [];

const logDir = path.join(os.tmpdir(), 'cardiosys');
fs.mkdirSync(logDir, { recursive: true });
const logFile = path.join(logDir, kind + '-events.jsonl');
function logEvent(event, extra) {
  const rec = Object.assign({ ts: new Date().toISOString(), app: kind, event }, extra || {});
  fs.appendFileSync(logFile, JSON.stringify(rec) + '\n');
}

function pdfEscape(s) { return String(s).replace(/[^\x20-\x7e]/g, '?').replace(/([\\()])/g, '\\$1'); }
function makePdf(rec) {
  const lines = [
    'CardioSys - Cardiac Catheterisation Report',
    'SYNTHETIC TEST DATA - NOT A REAL PATIENT',
    '',
    `Procedure no: ${rec.proc_no}`,
    `Patient: ${rec.patient_name}   MRN: ${rec.mrn}   DOB: ${rec.dob}   Sex: ${rec.sex}`,
    `Procedure: ${rec.procedure}   Date: ${rec.proc_date}`,
    `Cardiologist: ${rec.cardiologist}`,
    '',
    `LVEF: ${rec.lvef}%   Aortic pressure: ${rec.ao_pressure} mmHg`,
    `LVEDP: ${rec.lv_edp} mmHg   Cardiac output: ${rec.cardiac_output} L/min`,
    `Medications: ${rec.medications.split(';').join(', ')}`,
    '',
    rec.signed === 'Y' ? 'Report status: signed' : 'Report status: DRAFT (unsigned)',
  ];
  const content = 'BT /F1 11 Tf 50 790 Td 16 TL\n' + lines.map((l) => `(${pdfEscape(l)}) Tj T*`).join('\n') + '\nET\n';
  const objs = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    `<< /Length ${Buffer.byteLength(content, 'latin1')} >>\nstream\n${content}endstream`,
  ];
  let out = '%PDF-1.4\n';
  const offsets = [];
  objs.forEach((o, i) => { offsets.push(Buffer.byteLength(out, 'latin1')); out += `${i + 1} 0 obj\n${o}\nendobj\n`; });
  const xref = Buffer.byteLength(out, 'latin1');
  out += `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n`;
  offsets.forEach((o) => { out += `${String(o).padStart(10, '0')} 00000 n \n`; });
  out += `trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(out, 'latin1');
}

let win = null;

ipcMain.handle('cis:config', () => ({ fast: opts.fast, chaos: opts.chaos, dataOk: procedures.length > 0, dataPath: opts.data }));
ipcMain.handle('cis:rand', () => rand());
ipcMain.handle('cis:log', (_e, event, extra) => { logEvent(event, extra); });
ipcMain.handle('cis:find', (_e, procNo) => procedures.find((p) => p.proc_no === String(procNo).trim().toUpperCase()) || null);
ipcMain.handle('cis:login', async (_e, user, pass) => {
  if (user === 'cardio1' && pass === 'Test-1234') { logEvent('login_ok', { user }); return true; }
  logEvent('login_fail', { user });
  await message('Invalid user ID or password.', ['OK'], 'error');
  return false;
});
ipcMain.handle('cis:message', (_e, text, buttons) => message(text, buttons || ['OK'], 'info'));
ipcMain.handle('cis:save', async (_e, procNo) => {
  const rec = procedures.find((p) => p.proc_no === procNo);
  const r = await dialog.showSaveDialog(win, {
    title: 'Save report as',
    defaultPath: path.join(app.getPath('documents'), `${procNo}_cath_report.pdf`),
    filters: [{ name: 'PDF files', extensions: ['pdf'] }],
  });
  if (r.canceled || !r.filePath) { logEvent('save_cancel', { proc_no: procNo }); return null; }
  const bytes = makePdf(rec);
  fs.writeFileSync(r.filePath, bytes);
  logEvent('saved', { proc_no: procNo, path: r.filePath, bytes: bytes.length });
  return r.filePath;
});

async function message(text, buttons, type) {
  logEvent('dialog', { text, kind: 'native' });
  const r = await dialog.showMessageBox(win, { type, title: 'CardioSys', message: text, buttons, defaultId: 0, cancelId: buttons.length - 1, noLink: true });
  const answer = buttons[r.response];
  logEvent('dialog_answer', { text, answer });
  return answer;
}

app.whenReady().then(() => {
  logEvent('start', { seed: opts.seed, chaos: opts.chaos, pid: process.pid });
  win = new BrowserWindow({
    width: 1180, height: 780, title: 'CardioSys — Sign in', backgroundColor: '#eef2f6',
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: false },
  });
  win.setMenuBarVisibility(false);
  win.loadFile(path.join(__dirname, opts.canvas ? 'canvas' : 'renderer', 'index.html'));
});
app.on('window-all-closed', () => app.quit());
