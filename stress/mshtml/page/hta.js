// window.cis for the HTA build. mshta.exe has no host program around the page, so this does
// what the WinForms host does in C#, in JScript over ActiveX:
//   files     Scripting.FileSystemObject (procedures.csv, the event log, the PDF)
//   messages  WScript.Shell.Popup: a native message box captioned "CardioSys", in mshta.exe
//   Save As   an HTA has no file dialog of its own, so "Save report as" is an in-page dialog
//             with a path box; replacing a file asks with confirm(), MSHTML's own box.
// Command line, as for the other builds: --chaos <p> --seed <n> --data <csv> --fast
(function () {
  'use strict';
  var fso = new ActiveXObject('Scripting.FileSystemObject');
  var shell = new ActiveXObject('WScript.Shell');
  var here = fso.GetParentFolderName(decodeURIComponent(location.pathname.replace(/^\//, '')).replace(/\//g, '\\'));
  var opt = { chaos: 0.2, seed: new Date().getTime() % 2147483647, fast: false,
              data: fso.BuildPath(fso.GetParentFolderName(fso.GetParentFolderName(here)), 'data\\procedures.csv') };

  // The HTA's command line is '"<path>.hta" <args>'; split it on spaces outside quotes.
  var words = (cisapp.commandLine.match(/"[^"]*"|\S+/g) || []).slice(1);
  for (var i = 0; i < words.length; i++) {
    var w = words[i].replace(/^"|"$/g, '');
    if (w === '--chaos' && i + 1 < words.length) opt.chaos = Math.max(0, Math.min(1, parseFloat(words[++i]) || 0));
    else if (w === '--seed' && i + 1 < words.length) opt.seed = parseInt(words[++i], 10) || 1;
    else if (w === '--data' && i + 1 < words.length) opt.data = words[++i].replace(/^"|"$/g, '');
    else if (w === '--fast') opt.fast = true;
  }

  // Seeded Park-Miller generator, so a seed replays the same prompts. The product stays below
  // 2^53, so plain doubles keep it exact (IE11 has no Math.imul).
  var state = (opt.seed % 2147483646) + 1;
  function rand() {
    state = (state * 48271) % 2147483647;
    return (state - 1) / 2147483646;
  }

  var logDir = fso.BuildPath(shell.ExpandEnvironmentStrings('%TEMP%'), 'cardiosys');
  var logFile = fso.BuildPath(logDir, 'hta-events.jsonl');
  function pad(n, w) { n = String(n); while (n.length < (w || 2)) n = '0' + n; return n; }
  function stamp() {
    var d = new Date();
    return d.getUTCFullYear() + '-' + pad(d.getUTCMonth() + 1) + '-' + pad(d.getUTCDate()) + 'T' +
      pad(d.getUTCHours()) + ':' + pad(d.getUTCMinutes()) + ':' + pad(d.getUTCSeconds()) + '.' + pad(d.getUTCMilliseconds(), 3) + 'Z';
  }
  function event(ev, extra) {
    try {
      if (!fso.FolderExists(logDir)) fso.CreateFolder(logDir);
      var rec = { ts: stamp(), app: 'hta', event: ev };
      for (var k in extra) if (extra.hasOwnProperty(k)) rec[k] = String(extra[k]);
      // FileSystemObject writes ANSI, so keep the line ASCII.
      var line = JSON.stringify(rec).replace(/[\u0080-￿]/g, function (c) { return '\\u' + pad(c.charCodeAt(0).toString(16), 4); });
      var f = fso.OpenTextFile(logFile, 8, true, 0);
      f.Write(line + '\n');
      f.Close();
    } catch (e) {
      // best-effort log; never stop the app over it
    }
  }

  var procs = [];
  (function load() {
    if (!fso.FileExists(opt.data)) return;
    var f = fso.OpenTextFile(opt.data, 1, false, 0);
    var text = f.AtEndOfStream ? '' : f.ReadAll();
    f.Close();
    var lines = text.split(/\r?\n/), head = lines[0].split(',');
    for (var r = 1; r < lines.length; r++) {
      if (!/\S/.test(lines[r])) continue;
      var cells = lines[r].split(','), row = {};
      for (var c = 0; c < head.length; c++) row[head[c]] = c < cells.length ? cells[c] : '';
      procs.push(row);
    }
  })();
  function find(procNo) {
    var q = String(procNo || '').replace(/^\s+|\s+$/g, '').toUpperCase();
    for (var i = 0; i < procs.length; i++) if (procs[i].proc_no.toUpperCase() === q) return procs[i];
    return null;
  }

  function message(text) {
    event('dialog', { text: text, kind: 'native' });
    shell.Popup(text, 0, 'CardioSys', 64);
    event('dialog_answer', { text: text, answer: 'OK' });
    return 'OK';
  }

  // One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
  function makePdf(r) {
    function g(k) { return r[k] || ''; }
    function e(s) { return String(s).replace(/[^\x20-\x7e]/g, '?').replace(/([()\\])/g, '\\$1'); }
    var lines = ['CardioSys - Cardiac Catheterisation Report', 'SYNTHETIC TEST DATA - NOT A REAL PATIENT', '',
      'Procedure no: ' + g('proc_no'),
      'Patient: ' + g('patient_name') + '   MRN: ' + g('mrn') + '   DOB: ' + g('dob') + '   Sex: ' + g('sex'),
      'Procedure: ' + g('procedure') + '   Date: ' + g('proc_date'),
      'Cardiologist: ' + g('cardiologist'), '',
      'LVEF: ' + g('lvef') + '%   Aortic pressure: ' + g('ao_pressure') + ' mmHg',
      'LVEDP: ' + g('lv_edp') + ' mmHg   Cardiac output: ' + g('cardiac_output') + ' L/min',
      'Medications: ' + g('medications').replace(/;/g, ', '), '',
      g('signed') === 'Y' ? 'Report status: signed' : 'Report status: DRAFT (unsigned)'];
    var content = 'BT /F1 11 Tf 50 790 Td 16 TL\n';
    for (var i = 0; i < lines.length; i++) content += '(' + e(lines[i]) + ') Tj T*\n';
    content += 'ET\n';
    var objs = ['<< /Type /Catalog /Pages 2 0 R >>', '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      '<< /Length ' + content.length + ' >>\nstream\n' + content + 'endstream'];
    var pdf = '%PDF-1.4\n', offs = [];
    for (var o = 0; o < objs.length; o++) { offs.push(pdf.length); pdf += (o + 1) + ' 0 obj\n' + objs[o] + '\nendobj\n'; }
    var xref = pdf.length;
    pdf += 'xref\n0 ' + (objs.length + 1) + '\n0000000000 65535 f \n';
    for (var x = 0; x < offs.length; x++) pdf += pad(offs[x], 10) + ' 00000 n \n';
    return pdf + 'trailer\n<< /Size ' + (objs.length + 1) + ' /Root 1 0 R >>\nstartxref\n' + xref + '\n%%EOF\n';
  }

  // The in-page "Save report as" dialog.
  function save(procNo) {
    var rec = find(procNo);
    var docs = shell.SpecialFolders('MyDocuments');
    var box = document.getElementById('save-dialog');
    if (!box) {
      box = document.createElement('div');
      box.id = 'save-dialog';
      box.className = 'modal';
      box.setAttribute('role', 'dialog');
      box.setAttribute('aria-label', 'Save report as');
      box.innerHTML = '<div class="modal-box"><div class="modal-title">Save report as</div>' +
        '<p><label for="save-path">File name</label><input id="save-path" style="width:100%"></p>' +
        '<div class="modal-buttons"><button id="save-ok" class="primary">Save</button><button id="save-cancel">Cancel</button></div></div>';
      document.body.appendChild(box);
    }
    var path = document.getElementById('save-path');
    path.value = fso.BuildPath(docs, procNo + '_cath_report.pdf');
    box.removeAttribute('hidden');
    path.focus();
    var close = function () { box.setAttribute('hidden', 'hidden'); };
    document.getElementById('save-cancel').onclick = function () {
      close();
      event('save_cancel', { proc_no: procNo });
    };
    document.getElementById('save-ok').onclick = function () {
      var file = path.value.replace(/^\s+|\s+$/g, '');
      if (!rec || !file) return;
      if (fso.FileExists(file)) {
        var text = "'" + fso.GetFileName(file) + "' already exists. Do you want to replace it?";
        event('dialog', { text: text, kind: 'mshtml' });
        var yes = window.confirm(text);
        event('dialog_answer', { text: text, answer: yes ? 'OK' : 'Cancel' });
        if (!yes) return;
      }
      var pdf = makePdf(rec);
      var f = fso.CreateTextFile(file, true, false);
      f.Write(pdf);
      f.Close();
      close();
      event('saved', { proc_no: procNo, path: file, bytes: pdf.length });
    };
    return '';
  }

  window.cis = {
    config: function () {
      return JSON.stringify({ fast: opt.fast, chaos: opt.chaos, dataOk: procs.length > 0, dataPath: opt.data, build: 'HTA' });
    },
    rand: rand,
    log: function (ev, json) { event(ev, json ? JSON.parse(json) : {}); },
    find: function (procNo) { var r = find(procNo); return r ? JSON.stringify(r) : ''; },
    login: function (user, pass) {
      if (user === 'cardio1' && pass === 'Test-1234') { event('login_ok', { user: user }); return true; }
      event('login_fail', { user: user });
      message('Invalid user ID or password.');
      return false;
    },
    message: message,
    save: save
  };

  event('start', { seed: opt.seed, chaos: opt.chaos.toFixed(3), build: 'hta', data: opt.data });
  window.resizeTo(1180, 780);
  window.moveTo(Math.max(0, (screen.availWidth - 1180) / 2), Math.max(0, (screen.availHeight - 780) / 2));
})();
