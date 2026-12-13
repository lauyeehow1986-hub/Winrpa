// The CardioSys views, written into the page by both MSHTML builds (index.html for the WinForms
// WebBrowser host, cardiosys.hta for mshta.exe), so the two share one copy of the markup.
document.write([
  '<div class="topbar"><span class="brand">♥ CardioSys</span><span class="sub">Cardiology Information System · prototype · synthetic data</span>',
  '<span id="who" class="who"></span></div>',

  '<div id="view-login" class="view card login">',
  '<h1>Sign in</h1>',
  '<label for="user">User ID</label><input id="user" autocomplete="off">',
  '<label for="pass">Password</label><input id="pass" type="password">',
  '<button id="login-btn" class="primary">Log in</button>',
  '<p class="hint">Authorised staff only. Test build.</p>',
  '</div>',

  '<div id="view-splash" class="view card splash" hidden>',
  '<h2>Loading CardioSys…</h2>',
  '<div class="bar"><div id="bar-fill"></div></div>',
  '<p id="splash-step">Connecting to procedure database</p>',
  '</div>',

  '<div id="view-home" class="view" hidden>',
  '<div class="toolbar">',
  '<label for="proc-input">Procedure no.</label><input id="proc-input" autocomplete="off">',
  '<button id="search-btn" class="primary">Search</button>',
  '<button id="open-btn" disabled>Open</button>',
  '</div>',
  '<table id="results" class="grid">',
  '<thead><tr><th>Procedure no.</th><th>MRN</th><th>Patient</th><th>Procedure</th><th>Date</th><th>Cardiologist</th></tr></thead>',
  '<tbody id="results-body"></tbody>',
  '</table>',
  '<p id="results-empty" class="muted">Enter a procedure number and press Search.</p>',
  '</div>',

  '<div id="view-record" class="view" hidden>',
  '<div class="banner">',
  '<div><b id="b-name"></b> · MRN <span id="b-mrn"></span> · DOB <span id="b-dob"></span> · <span id="b-sex"></span></div>',
  '<div><span id="b-proc"></span> · <span id="b-proc-no"></span></div>',
  '<div class="banner-actions" id="banner-actions"></div>',
  '</div>',
  '<div class="tabs" id="tabs" role="tablist"></div>',
  '<div class="tabpanel" id="tab-summary" data-tab="Summary"></div>',
  '<div class="tabpanel" id="tab-procedure" data-tab="Procedure" hidden></div>',
  '<div class="tabpanel" id="tab-haemo" data-tab="Haemodynamics" hidden></div>',
  '<div class="tabpanel" id="tab-meds" data-tab="Medications" hidden></div>',
  '<div class="tabpanel" id="tab-reports" data-tab="Reports" hidden><div id="docs"></div><div id="export-slot"></div></div>',
  '</div>',

  '<div id="modal" class="modal" hidden role="dialog" aria-labelledby="modal-text">',
  '<div class="modal-box"><div class="modal-title">CardioSys</div>',
  '<p id="modal-text"></p><div id="modal-buttons" class="modal-buttons"></div></div>',
  '</div>'
].join('\n'));
