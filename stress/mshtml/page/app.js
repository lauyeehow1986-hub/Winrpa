// CardioSys page for the MSHTML builds (the WinForms WebBrowser host and the HTA). It is the
// Electron renderer rewritten for Internet Explorer 11's engine: ES5 only (no arrow functions,
// promises, async or template strings), because that is all MSHTML runs.
// The host supplies window.cis with synchronous methods:
//   config() -> JSON string, rand() -> number, log(event, json), find(procNo) -> JSON or "",
//   login(user, pass) -> bool (shows its own error box), message(text) -> "OK",
//   save(procNo) -> path or "" (the host's own Save As; the HTA has none, see hta.js).
// Prompts use all three kinds of dialog an MSHTML app has:
//   alert()   "No procedure found"            MSHTML's own message box (#32770)
//   confirm() "Record not filled ..."         MSHTML's own OK/Cancel box (#32770)
//   in-page   "Unsigned report ..."           a <div role="dialog"> with Yes/No buttons
//   host      "Session will expire ..."       the host's native message box
(function () {
  'use strict';
  function $(id) { return document.getElementById(id); }
  function rid() { return 'btn-' + Math.random().toString(36).slice(2, 9); }
  var TABS = ['Summary', 'Procedure', 'Haemodynamics', 'Medications', 'Reports'];
  var cfg = { fast: false, chaos: 0.2 };
  var current = null;
  var currentTab = 'Summary';
  var busy = false;

  function parse(s) { return s ? JSON.parse(s) : null; }
  function log(ev, extra) { window.cis.log(ev, JSON.stringify(extra || {})); }
  function setText(el, s) { el.innerText = s; }
  function hide(el, yes) { if (yes) el.setAttribute('hidden', 'hidden'); else el.removeAttribute('hidden'); }
  function on(el, ev, fn) { el.attachEvent ? el.attachEvent('on' + ev, fn) : el.addEventListener(ev, fn); }

  function show(view) {
    var all = ['login', 'splash', 'home', 'record'];
    for (var i = 0; i < all.length; i++) hide($('view-' + all[i]), all[i] !== view);
  }

  // In-page modal: calls done(label) with the button pressed.
  function modal(text, buttons, done) {
    log('dialog', { text: text, kind: 'in-page' });
    setText($('modal-text'), text);
    var box = $('modal-buttons');
    box.innerHTML = '';
    for (var i = 0; i < buttons.length; i++) {
      (function (label, first) {
        var b = document.createElement('button');
        b.id = rid();
        setText(b, label);
        if (first) b.className = 'primary';
        on(b, 'click', function () {
          hide($('modal'), true);
          log('dialog_answer', { text: text, answer: label });
          done(label);
        });
        box.appendChild(b);
      })(buttons[i], i === 0);
    }
    hide($('modal'), false);
    box.firstChild.focus();
  }

  // MSHTML's own boxes. They block the script, so the answer is known when they return.
  function pageAlert(text) {
    log('dialog', { text: text, kind: 'mshtml' });
    window.alert(text);
    log('dialog_answer', { text: text, answer: 'OK' });
  }
  function pageConfirm(text) {
    log('dialog', { text: text, kind: 'mshtml' });
    var ok = window.confirm(text);
    log('dialog_answer', { text: text, answer: ok ? 'OK' : 'Cancel' });
    return ok;
  }

  function maybeSessionWarning() {
    if (cfg.chaos > 0 && window.cis.rand() < cfg.chaos) window.cis.message('Session will expire in 5 minutes.');
  }

  function doLogin() {
    var user = $('user').value.replace(/^\s+|\s+$/g, '');
    if (!window.cis.login(user, $('pass').value)) { $('pass').value = ''; $('pass').focus(); return; }
    setText($('who'), 'Signed in: ' + user);
    show('splash');
    document.title = 'CardioSys — Loading';
    var total = cfg.fast ? 300 : 2000 + Math.floor(window.cis.rand() * 4000);
    var steps = ['Connecting to procedure database', 'Loading worklists', 'Checking report signatures', 'Starting'];
    var t0 = new Date().getTime();
    (function tick() {
      var f = (new Date().getTime() - t0) / total;
      if (f >= 1) {
        document.title = 'CardioSys — ' + (cfg.build || 'MSHTML');
        goHome();
        return;
      }
      $('bar-fill').style.width = Math.round(f * 100) + '%';
      setText($('splash-step'), steps[Math.min(steps.length - 1, Math.floor(f * steps.length))]);
      setTimeout(tick, 50);
    })();
  }

  function clearRows() {
    var tb = $('results-body');
    while (tb.rows.length) tb.deleteRow(0);
  }

  function goHome() {
    current = null;
    $('proc-input').value = '';
    clearRows();
    hide($('results-empty'), false);
    $('open-btn').disabled = true;
    show('home');
    $('proc-input').focus();
  }

  function doSearch() {
    var q = $('proc-input').value.replace(/^\s+|\s+$/g, '');
    if (!q) return;
    log('search', { proc_no: q });
    clearRows();
    var wait = $('results-body').insertRow(-1).insertCell(-1);
    wait.colSpan = 6;
    wait.className = 'muted';
    setText(wait, 'Searching…');
    setTimeout(function () {
      var rec = parse(window.cis.find(q));
      clearRows();
      if (!rec) {
        hide($('results-empty'), false);
        pageAlert('No procedure found for ' + q + '.');
        $('proc-input').focus();
        return;
      }
      hide($('results-empty'), true);
      var tr = $('results-body').insertRow(-1);
      tr.tabIndex = 0;
      var keys = ['proc_no', 'mrn', 'patient_name', 'procedure', 'proc_date', 'cardiologist'];
      for (var i = 0; i < keys.length; i++) setText(tr.insertCell(-1), rec[keys[i]]);
      on(tr, 'click', function () { tr.className = 'sel'; $('open-btn').disabled = false; });
      on(tr, 'dblclick', function () { openRecord(rec); });
      on(tr, 'keydown', function (e) { if ((e || window.event).keyCode === 13) openRecord(rec); });
      $('open-btn').onclick = function () { openRecord(rec); };
    }, cfg.fast ? 50 : 300 + Math.floor(window.cis.rand() * 900));
  }

  function esc(s) {
    return String(s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; });
  }
  function kv(pairs) {
    var h = '<table class="kv">';
    for (var i = 0; i < pairs.length; i++) h += '<tr><th>' + pairs[i][0] + '</th><td>' + pairs[i][1] + '</td></tr>';
    return h + '</table>';
  }

  function button(label, cls, fn) {
    var b = document.createElement('button');
    b.id = rid();
    setText(b, label);
    if (cls) b.className = cls;
    on(b, 'click', fn);
    return b;
  }

  function openRecord(rec) {
    current = rec;
    log('open', { proc_no: rec.proc_no });
    setText($('b-name'), rec.patient_name);
    setText($('b-mrn'), rec.mrn);
    setText($('b-dob'), rec.dob);
    setText($('b-sex'), rec.sex);
    setText($('b-proc'), rec.procedure);
    setText($('b-proc-no'), rec.proc_no);
    var e = {};
    for (var k in rec) if (rec.hasOwnProperty(k)) e[k] = esc(rec[k]);
    function miss(name, value) { return rec.missing_field === name ? '<i class="missing">not recorded</i>' : value; }
    $('tab-summary').innerHTML = kv([['Patient', e.patient_name], ['MRN', e.mrn], ['Date of birth', e.dob], ['Sex', e.sex], ['Attending', e.cardiologist]]);
    $('tab-procedure').innerHTML = kv([['Procedure', e.procedure], ['Date', e.proc_date], ['Operator', e.cardiologist],
      ['Contrast volume', miss('Contrast volume', '120 mL')], ['Access site', miss('Access site', 'Right radial')],
      ['Fluoroscopy time', miss('Fluoroscopy time', '9.4 min')]]);
    $('tab-haemo').innerHTML = kv([['LVEF', e.lvef + ' %'], ['Aortic pressure', e.ao_pressure + ' mmHg'], ['LVEDP', e.lv_edp + ' mmHg'], ['Cardiac output', e.cardiac_output + ' L/min']]);
    var meds = rec.medications.split(';'), ml = '<ul class="meds">';
    for (var m = 0; m < meds.length; m++) ml += '<li>' + esc(meds[m]) + '</li>';
    $('tab-meds').innerHTML = ml + '</ul>' + kv([['Allergy status', miss('Allergy status', 'No known drug allergies')]]);
    $('docs').innerHTML = '<table class="grid docs"><thead><tr><th>Document</th><th>Type</th><th>Status</th></tr></thead><tbody>' +
      '<tr><td>Catheterisation report</td><td>PDF</td><td>' + (rec.signed === 'Y' ? 'Signed' : 'Draft') + '</td></tr>' +
      '<tr><td>Consent form</td><td>Scan</td><td>Filed</td></tr></tbody></table>';

    // Buttons rebuilt with fresh ids each time a record opens.
    var tabs = $('tabs');
    tabs.innerHTML = '';
    for (var t = 0; t < TABS.length; t++) {
      (function (name) {
        var b = button(name, 'tab', function () { switchTab(name); });
        b.setAttribute('role', 'tab');
        tabs.appendChild(b);
      })(TABS[t]);
    }
    $('banner-actions').innerHTML = '';
    $('banner-actions').appendChild(button('⌂ Home', '', function () { log('home', {}); goHome(); }));
    $('export-slot').innerHTML = '';
    $('export-slot').appendChild(button('Export PDF', 'primary', doExport));
    setTab('Summary');
    show('record');
  }

  function setTab(t) {
    currentTab = t;
    var panels = $('view-record').getElementsByTagName('div');
    for (var i = 0; i < panels.length; i++) {
      if (panels[i].className.indexOf('tabpanel') >= 0) hide(panels[i], panels[i].getAttribute('data-tab') !== t);
    }
    var bs = $('tabs').children;
    for (var j = 0; j < bs.length; j++) {
      var on_ = bs[j].innerText === t;
      bs[j].className = on_ ? 'tab active' : 'tab';
      bs[j].setAttribute('aria-selected', String(on_));
    }
  }

  function switchTab(t) {
    if (busy || t === currentTab) return;
    busy = true;
    try {
      if (t === 'Reports' && currentTab === 'Medications' && current.missing_field &&
          !pageConfirm('Record not filled: ' + current.missing_field + ' is missing. Continue anyway?')) return;
      maybeSessionWarning();
      log('tab', { proc_no: current.proc_no, tab: t });
      setTab(t);
    } finally {
      busy = false;
    }
  }

  function doExport() {
    if (busy) return;
    busy = true;
    var finish = function (go) {
      try {
        if (go) { maybeSessionWarning(); window.cis.save(current.proc_no); }
      } finally {
        busy = false;
      }
    };
    if (current.signed !== 'Y') {
      modal('Unsigned report. Export a draft copy?', ['Yes', 'No'], function (a) { finish(a === 'Yes'); });
    } else {
      finish(true);
    }
  }

  function start() {
    cfg = parse(window.cis.config());
    on($('login-btn'), 'click', doLogin);
    on($('pass'), 'keydown', function (e) { if ((e || window.event).keyCode === 13) doLogin(); });
    on($('search-btn'), 'click', doSearch);
    on($('proc-input'), 'keydown', function (e) { if ((e || window.event).keyCode === 13) doSearch(); });
    if (!cfg.dataOk) pageAlert('Procedure data not found. Start with --data <procedures.csv>.');
    $('user').focus();
  }

  // window.cis comes from the host: the WinForms build sets it from window.external before the
  // page loads its script, the HTA defines it in hta.js.
  if (document.readyState === 'complete') start(); else on(window, 'load', start);
})();
