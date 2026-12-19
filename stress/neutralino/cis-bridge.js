// window.cis for the Neutralino build: the calls the Electron preload offers, made with
// Neutralino's own native API (os, filesystem, window). Each call is a JSON message over the
// WebSocket the neutralino binary serves on 127.0.0.1; there is no app-specific host code.
// All data is synthetic. This is a test target, not medical software.
(() => {
  'use strict';
  const N = window.Neutralino;
  N.init();

  const args = window.NL_ARGS || [];
  const arg = (name, dflt) => {
    const i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : dflt;
  };
  const opts = {
    chaos: Math.min(1, Math.max(0, parseFloat(arg('--chaos', '0.2')) || 0)),
    seed: parseInt(arg('--seed', String(Date.now() % 2147483647)), 10),
    fast: args.includes('--fast'),
    data: arg('--data', null),
  };

  // mulberry32, as in the Electron build, so --seed replays the same chaos.
  let rngState = opts.seed >>> 0;
  function rand() {
    rngState = (rngState + 0x6d2b79f5) >>> 0;
    let t = rngState;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  }

  const parent = (p) => p.replace(/[\\/][^\\/]*$/, '');
  async function exists(p) {
    try { await N.filesystem.getStats(p); return true; } catch (e) { return false; }
  }
  // procedures.csv in the app folder or up to five folders above it (NL_PATH is the exe's folder).
  async function findData() {
    let dir = window.NL_PATH || '.';
    for (let i = 0; i < 6; i++) {
      for (const rel of ['data/procedures.csv', 'stress/data/procedures.csv']) {
        if (await exists(dir + '/' + rel)) return dir + '/' + rel;
      }
      dir = parent(dir);
    }
    return null;
  }

  function parseCsv(text) {
    const lines = text.split(/\r?\n/).filter(Boolean);
    const head = lines.shift().split(',');
    return lines.map((l) => {
      const cells = l.split(',');
      const row = {};
      head.forEach((h, i) => { row[h] = cells[i] || ''; });
      return row;
    });
  }

  // Events go to %TEMP%\cardiosys\neutralino-events.jsonl, one append at a time, in call order.
  let logFile = null;
  let logQ = Promise.resolve();
  function logEvent(event, extra) {
    const rec = Object.assign({ ts: new Date().toISOString(), app: 'neutralino', event }, extra || {});
    logQ = logQ.then(() => N.filesystem.appendFile(logFile, JSON.stringify(rec) + '\n')).catch(() => {});
    return logQ;
  }

  let procedures = [];
  const ready = (async () => {
    const dir = (await N.os.getEnv('TEMP')) + '\\cardiosys';
    try { await N.filesystem.createDirectory(dir); } catch (e) { /* already there */ }
    logFile = dir + '\\neutralino-events.jsonl';
    logEvent('start', { seed: opts.seed, chaos: opts.chaos, pid: window.NL_PID || null });
    if (!opts.data) opts.data = await findData();
    if (opts.data) procedures = parseCsv(await N.filesystem.readFile(opts.data));
  })();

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
    // Every character is printable ASCII after pdfEscape, so string length is byte length.
    const content = 'BT /F1 11 Tf 50 790 Td 16 TL\n' + lines.map((l) => `(${pdfEscape(l)}) Tj T*`).join('\n') + '\nET\n';
    const objs = [
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      `<< /Length ${content.length} >>\nstream\n${content}endstream`,
    ];
    let out = '%PDF-1.4\n';
    const offsets = [];
    objs.forEach((o, i) => { offsets.push(out.length); out += `${i + 1} 0 obj\n${o}\nendobj\n`; });
    const xref = out.length;
    out += `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n`;
    offsets.forEach((o) => { out += `${String(o).padStart(10, '0')} 00000 n \n`; });
    out += `trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
    const bytes = new Uint8Array(out.length);
    for (let i = 0; i < out.length; i++) bytes[i] = out.charCodeAt(i);
    return bytes;
  }

  // Message boxes are the binary's own MessageBox, with OK only, like the other builds.
  async function message(text, isError) {
    await logEvent('dialog', { text, kind: 'native' });
    await N.os.showMessageBox('CardioSys', text, 'OK', isError ? 'ERROR' : 'INFO');
    await logEvent('dialog_answer', { text, answer: 'OK' });
    return 'OK';
  }

  const find = (procNo) => procedures.find((p) => p.proc_no === String(procNo).trim().toUpperCase()) || null;

  window.cis = {
    config: async () => {
      await ready;
      return { build: 'Neutralino', fast: opts.fast, chaos: opts.chaos, dataOk: procedures.length > 0, dataPath: opts.data };
    },
    rand: async () => { await ready; return rand(); },
    log: async (event, extra) => { await ready; await logEvent(event, extra); },
    find: async (procNo) => { await ready; return find(procNo); },
    login: async (user, pass) => {
      await ready;
      if (user === 'cardio1' && pass === 'Test-1234') { await logEvent('login_ok', { user }); return true; }
      await logEvent('login_fail', { user });
      await message('Invalid user ID or password.', true);
      return false;
    },
    message: async (text) => { await ready; return message(text, false); },
    save: async (procNo) => {
      await ready;
      const rec = find(procNo);
      const docs = await N.os.getPath('documents');
      const file = await N.os.showSaveDialog('Save report as', {
        defaultPath: docs + '\\' + procNo + '_cath_report.pdf',
        filters: [{ name: 'PDF files', extensions: ['pdf'] }],
      });
      if (!file) { await logEvent('save_cancel', { proc_no: procNo }); return null; }
      const bytes = makePdf(rec);
      await N.filesystem.writeBinaryFile(file, bytes.buffer);
      await logEvent('saved', { proc_no: procNo, path: file, bytes: bytes.length });
      return file;
    },
  };

  // The binary does not copy document.title to the window, so the bridge sends each new title.
  const sync = () => N.window.setTitle(document.title).catch(() => {});
  document.addEventListener('DOMContentLoaded', () => {
    sync();
    const t = document.querySelector('title');
    if (t) new MutationObserver(sync).observe(t, { childList: true, characterData: true, subtree: true });
  });
  N.events.on('windowClose', () => N.app.exit());
})();
