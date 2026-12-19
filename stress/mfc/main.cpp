// CardioSys (MFC Feature Pack) - test target for winrpa. Synthetic data only.
// The same workflow as the Win32 build, in the controls an MFC line-of-business app of the
// 2010s is made of: a CMFCRibbonBar (Home and Export PDF are ribbon elements, which have no
// window handles), a CMFCRibbonStatusBar for the status text, owner-draw CMFCButtons (Log in,
// Search, Open), CMFCListCtrl lists and a CMFCPropertyGridCtrl that shows each tab's fields.
// The message boxes, Save As and the PDF come from ../win32/core.h. Built with Visual C++ and
// MFC in a DLL (build.cmd).
#include <afxwin.h>
#include <afxext.h>
#include <afxcmn.h>
#include <afxdisp.h>
#include <afxcontrolbars.h>

#include "../win32/core.h"

#include <shellapi.h>

#include <algorithm>

// ---------------------------------------------------------------- ids
enum {
  ID_TITLE = 10, ID_LBL_USER = 11, ID_LBL_PASS = 12, ID_USER = 101, ID_PASS = 102,
  ID_PROC = 201, ID_SEARCH = 202, ID_OPEN = 203, ID_RESULTS = 204,
  ID_BANNER = 205, ID_TABS = 206, ID_GRID = 207, ID_DOCS = 208, ID_LBL_PROC = 209,
  TIMER_SPLASH = 1, TIMER_SEARCH = 2
};
// Ribbon commands sit in MFC's command range, apart from the control ids.
enum { ID_CMD_HOME = 32771, ID_CMD_EXPORT = 32772, ID_CMD_PRINT = 32773, ID_STATUS_PANE = 32780 };

static const wchar_t* kTabs[] = {L"Summary", L"Procedure", L"Haemodynamics", L"Medications", L"Reports"};
static const int kReportsTab = 4, kMedsTab = 3;

static double g_scale = 1.0;
static HFONT g_font, g_bold;
static int S(int v) { return (int)(v * g_scale + 0.5); }
static void UseFont(CWnd& w, HFONT f = nullptr) { w.SetFont(CFont::FromHandle(f ? f : g_font)); }
// CEdit has no CreateEx of its own; a sunken edit is a CWnd::CreateEx on the EDIT class.
static BOOL MakeEdit(CEdit& e, DWORD style, const RECT& r, CWnd* parent, UINT id) {
  return e.CWnd::CreateEx(WS_EX_CLIENTEDGE, L"EDIT", L"", style, r, parent, id);
}
static LPCTSTR PlainClass() {
  return AfxRegisterWndClass(CS_DBLCLKS, ::LoadCursor(nullptr, IDC_ARROW), (HBRUSH)(COLOR_BTNFACE + 1),
                             ::LoadIcon(nullptr, IDI_APPLICATION));
}

class CMainFrame;
static CMainFrame* g_frame = nullptr;
static void ShowMain();

// ---------------------------------------------------------------- record pane and home pane
class CHost : public CWnd {
 public:
  CStatic lbl, banner;
  CEdit proc;
  CMFCButton search, open;
  CMFCListCtrl results, docs;
  CTabCtrl tabs;
  CMFCPropertyGridCtrl grid;
  int current = -1, prevTab = 0, found = -1;
  std::wstring pending;

  bool InRecord() const { return current >= 0; }
  void Build();
  void GoHome();
  void TryExport();

 protected:
  void Layout(int w, int h);
  void ShowTab(int t);
  void OpenRecord();
  void StartSearch();
  void FinishSearch();
  BOOL OnCommand(WPARAM wp, LPARAM lp) override;
  BOOL OnNotify(WPARAM wp, LPARAM lp, LRESULT* res) override;
  afx_msg void OnSize(UINT type, int cx, int cy);
  afx_msg void OnTimer(UINT_PTR id);
  DECLARE_MESSAGE_MAP()
};

class CMainFrame : public CFrameWndEx {
 public:
  CMFCRibbonBar ribbon;
  CMFCRibbonStatusBar statusBar;
  CMFCRibbonStatusBarPane* pane = nullptr;
  CHost host;
  void Status(const std::wstring& s) {
    if (!pane) return;
    pane->SetText(s.c_str());
    pane->Redraw();
  }

 protected:
  afx_msg int OnCreate(LPCREATESTRUCT cs);
  afx_msg void OnHome() {
    if (host.InRecord()) { LogEvent("home"); host.GoHome(); }
  }
  afx_msg void OnExport() { host.TryExport(); }
  afx_msg void OnUpdateHome(CCmdUI* ui) { ui->Enable(host.InRecord()); }
  afx_msg void OnUpdateExport(CCmdUI* ui) { ui->Enable(host.InRecord() && host.prevTab == kReportsTab); }
  afx_msg void OnUpdateStatus(CCmdUI* ui) { ui->Enable(TRUE); }
  afx_msg void OnSetFocus(CWnd*) { if (host.m_hWnd) host.SetFocus(); }
  DECLARE_MESSAGE_MAP()
};

BEGIN_MESSAGE_MAP(CMainFrame, CFrameWndEx)
  ON_WM_CREATE()
  ON_WM_SETFOCUS()
  ON_COMMAND(ID_CMD_HOME, &CMainFrame::OnHome)
  ON_COMMAND(ID_CMD_EXPORT, &CMainFrame::OnExport)
  ON_UPDATE_COMMAND_UI(ID_CMD_HOME, &CMainFrame::OnUpdateHome)
  ON_UPDATE_COMMAND_UI(ID_CMD_EXPORT, &CMainFrame::OnUpdateExport)
  ON_UPDATE_COMMAND_UI(ID_STATUS_PANE, &CMainFrame::OnUpdateStatus)
END_MESSAGE_MAP()

int CMainFrame::OnCreate(LPCREATESTRUCT cs) {
  if (CFrameWndEx::OnCreate(cs) == -1) return -1;
  if (!ribbon.Create(this)) return -1;
  // Text-only buttons: the category is given no image lists. Print has no handler, so MFC keeps
  // it disabled.
  CMFCRibbonCategory* cat = ribbon.AddCategory(L"Record", 0, 0);
  CMFCRibbonPanel* nav = cat->AddPanel(L"Navigate");
  nav->Add(new CMFCRibbonButton(ID_CMD_HOME, L"Home"));
  CMFCRibbonPanel* rep = cat->AddPanel(L"Report");
  rep->Add(new CMFCRibbonButton(ID_CMD_EXPORT, L"Export PDF"));
  rep->Add(new CMFCRibbonButton(ID_CMD_PRINT, L"Print"));
  if (!statusBar.Create(this)) return -1;
  pane = new CMFCRibbonStatusBarPane(ID_STATUS_PANE, L"Ready.", TRUE, nullptr,
                                     L"Opened CP-2026-0000. Searching for a procedure number");
  statusBar.AddElement(pane, L"Status");
  if (!host.CreateEx(WS_EX_CONTROLPARENT, PlainClass(), L"", WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN,
                     CRect(0, 0, 10, 10), this, AFX_IDW_PANE_FIRST))
    return -1;
  host.Build();
  return 0;
}

BEGIN_MESSAGE_MAP(CHost, CWnd)
  ON_WM_SIZE()
  ON_WM_TIMER()
END_MESSAGE_MAP()

static void AddColumns(CListCtrl& lv, std::initializer_list<std::pair<const wchar_t*, int>> cols) {
  int i = 0;
  for (auto& c : cols) lv.InsertColumn(i++, c.first, LVCFMT_LEFT, S(c.second));
}
static void SetRow(CListCtrl& lv, int row, std::initializer_list<std::wstring> cells) {
  int col = 0;
  for (const auto& s : cells) {
    if (col == 0) lv.InsertItem(row, s.c_str());
    else lv.SetItemText(row, col, s.c_str());
    col++;
  }
}

void CHost::Build() {
  const DWORD child = WS_CHILD | WS_VISIBLE;
  lbl.Create(L"Procedure no.", child | SS_LEFT, CRect(), this, ID_LBL_PROC);
  MakeEdit(proc, child | WS_TABSTOP | ES_AUTOHSCROLL, CRect(), this, ID_PROC);
  proc.SetCueBanner(L"CP-2026-0001");
  search.Create(L"Search", child | WS_TABSTOP | BS_OWNERDRAW, CRect(), this, ID_SEARCH);
  open.Create(L"Open", child | WS_TABSTOP | WS_DISABLED | BS_OWNERDRAW, CRect(), this, ID_OPEN);
  results.Create(child | WS_TABSTOP | WS_BORDER | LVS_REPORT | LVS_SINGLESEL | LVS_SHOWSELALWAYS, CRect(), this,
                 ID_RESULTS);
  results.SetExtendedStyle(LVS_EX_FULLROWSELECT | LVS_EX_GRIDLINES | LVS_EX_DOUBLEBUFFER);
  AddColumns(results, {{L"Procedure no.", 120}, {L"MRN", 100}, {L"Patient", 160}, {L"Procedure", 220},
                       {L"Date", 100}, {L"Cardiologist", 130}});
  banner.Create(L"", WS_CHILD | SS_LEFT | SS_SUNKEN, CRect(), this, ID_BANNER);
  tabs.Create(WS_CHILD | WS_TABSTOP | WS_CLIPSIBLINGS, CRect(), this, ID_TABS);
  for (int i = 0; i < 5; i++) tabs.InsertItem(i, kTabs[i]);
  grid.Create(WS_CHILD | WS_BORDER | WS_TABSTOP, CRect(), this, ID_GRID);
  grid.EnableHeaderCtrl(FALSE);
  grid.EnableDescriptionArea(FALSE);
  grid.SetVSDotNetLook(TRUE);
  grid.MarkModifiedProperties(FALSE);
  docs.Create(WS_CHILD | WS_BORDER | LVS_REPORT | LVS_SINGLESEL, CRect(), this, ID_DOCS);
  docs.SetExtendedStyle(LVS_EX_FULLROWSELECT | LVS_EX_GRIDLINES);
  AddColumns(docs, {{L"Document", 260}, {L"Type", 100}, {L"Status", 120}});
  for (CWnd* w : std::initializer_list<CWnd*>{&lbl, &proc, &search, &open, &results, &tabs, &grid, &docs}) UseFont(*w);
  UseFont(banner, g_bold);
  grid.SetWindowPos(&wndTop, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
  docs.SetWindowPos(&wndTop, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
}

void CHost::OnSize(UINT type, int cx, int cy) {
  CWnd::OnSize(type, cx, cy);
  if (results.m_hWnd) Layout(cx, cy);
}

void CHost::Layout(int w, int h) {
  int top = S(12);
  lbl.MoveWindow(S(16), top + S(4), S(100), S(22));
  proc.MoveWindow(S(118), top, S(200), S(26));
  search.MoveWindow(S(328), top - S(1), S(90), S(28));
  open.MoveWindow(S(426), top - S(1), S(90), S(28));
  results.MoveWindow(S(16), top + S(42), w - S(32), (std::max)(S(40), h - top - S(54)));
  banner.MoveWindow(S(16), top, w - S(32), S(44));
  CRect tabr(S(16), top + S(52), w - S(16), (std::max)(top + S(120), h - S(12)));
  tabs.MoveWindow(&tabr);
  CRect inner(0, 0, tabr.Width(), tabr.Height());
  tabs.AdjustRect(FALSE, &inner);
  inner.OffsetRect(tabr.left, tabr.top);
  inner.DeflateRect(S(4), S(4));
  grid.MoveWindow(&inner);
  docs.MoveWindow(&inner);
}

void CHost::ShowTab(int t) {
  Rec& r = g_procs[current];
  auto miss = [&](const char* field, const wchar_t* normal) -> std::wstring {
    return r["missing_field"] == field ? L"(not recorded)" : normal;
  };
  bool reports = t == kReportsTab;
  if (!reports) {
    grid.RemoveAll();
    auto* g = new CMFCPropertyGridProperty(kTabs[t]);
    auto add = [&](const std::wstring& name, const std::wstring& v) {
      auto* p = new CMFCPropertyGridProperty(name.c_str(), COleVariant(v.c_str()), L"");
      p->AllowEdit(FALSE);
      g->AddSubItem(p);
    };
    switch (t) {
      case 0:
        add(L"Patient", W(r["patient_name"]));
        add(L"MRN", W(r["mrn"]));
        add(L"Date of birth", W(r["dob"]));
        add(L"Sex", W(r["sex"]));
        add(L"Cardiologist", W(r["cardiologist"]));
        break;
      case 1:
        add(L"Procedure", W(r["procedure"]));
        add(L"Date", W(r["proc_date"]));
        add(L"Contrast volume", miss("Contrast volume", L"120 mL"));
        add(L"Access site", miss("Access site", L"Right radial"));
        add(L"Fluoroscopy time", miss("Fluoroscopy time", L"9.4 min"));
        break;
      case 2:
        add(L"LVEF", W(r["lvef"]) + L" %");
        add(L"Aortic pressure", W(r["ao_pressure"]) + L" mmHg");
        add(L"LVEDP", W(r["lv_edp"]) + L" mmHg");
        add(L"Cardiac output", W(r["cardiac_output"]) + L" L/min");
        break;
      case 3: {
        int i = 1;
        for (auto& m : Split(r["medications"], ';')) add(L"Medication " + std::to_wstring(i++), W(m));
        add(L"Allergy status", miss("Allergy status", L"No known drug allergies"));
        break;
      }
    }
    grid.AddProperty(g);
  }
  grid.ShowWindow(reports ? SW_HIDE : SW_SHOW);
  docs.ShowWindow(reports ? SW_SHOW : SW_HIDE);
  prevTab = t;
}

void CHost::GoHome() {
  current = -1;
  found = -1;
  proc.SetWindowText(L"");
  results.DeleteAllItems();
  open.EnableWindow(FALSE);
  for (CWnd* w : std::initializer_list<CWnd*>{&banner, &tabs, &grid, &docs}) w->ShowWindow(SW_HIDE);
  for (CWnd* w : std::initializer_list<CWnd*>{&lbl, &proc, &search, &open, &results}) w->ShowWindow(SW_SHOW);
  g_frame->Status(L"Ready.");
  proc.SetFocus();
}

void CHost::OpenRecord() {
  if (found < 0) return;
  current = found;
  Rec& r = g_procs[current];
  LogEvent("open", {{"proc_no", r["proc_no"]}});
  std::wstring b = W(r["patient_name"]) + L"   MRN " + W(r["mrn"]) + L"   DOB " + W(r["dob"]) + L"   " + W(r["sex"]) +
                   L"\r\n" + W(r["procedure"]) + L"   " + W(r["proc_no"]);
  banner.SetWindowText(b.c_str());
  docs.DeleteAllItems();
  SetRow(docs, 0, {L"Catheterisation report", L"PDF", r["signed"] == "Y" ? L"Signed" : L"Draft"});
  SetRow(docs, 1, {L"Consent form", L"Scan", L"Filed"});
  for (CWnd* w : std::initializer_list<CWnd*>{&lbl, &proc, &search, &open, &results}) w->ShowWindow(SW_HIDE);
  banner.ShowWindow(SW_SHOW);
  tabs.ShowWindow(SW_SHOW);
  tabs.SetCurSel(0);
  ShowTab(0);
  g_frame->Status(L"Opened " + W(r["proc_no"]) + L".");
  tabs.SetFocus();
}

void CHost::StartSearch() {
  std::wstring q = Trim(GetText(proc.m_hWnd));
  if (q.empty()) return;
  LogEvent("search", {{"proc_no", U(q)}});
  pending = q;
  results.DeleteAllItems();
  found = -1;
  open.EnableWindow(FALSE);
  search.EnableWindow(FALSE);
  g_frame->Status(L"Searching\x2026");
  SetTimer(TIMER_SEARCH, g_fast ? 50 : 300 + (int)(Rand01() * 900), nullptr);
}

void CHost::FinishSearch() {
  KillTimer(TIMER_SEARCH);
  search.EnableWindow(TRUE);
  int i = FindProc(pending);
  if (i < 0) {
    g_frame->Status(L"No match.");
    Ask(g_frame->m_hWnd, L"No procedure found for " + pending + L".", MB_OK | MB_ICONWARNING);
    proc.SetFocus();
    return;
  }
  found = i;
  Rec& r = g_procs[i];
  SetRow(results, 0, {W(r["proc_no"]), W(r["mrn"]), W(r["patient_name"]), W(r["procedure"]), W(r["proc_date"]),
                      W(r["cardiologist"])});
  g_frame->Status(L"1 procedure found.");
}

void CHost::TryExport() {
  if (!InRecord() || prevTab != kReportsTab) return;
  Rec& r = g_procs[current];
  HWND owner = g_frame->m_hWnd;
  if (r["signed"] != "Y" && Ask(owner, L"Unsigned report. Export a draft copy?", MB_YESNO | MB_ICONQUESTION) != IDYES)
    return;
  MaybeSessionWarning(owner);
  SaveReport(owner, r);
}

void CHost::OnTimer(UINT_PTR id) {
  if (id == TIMER_SEARCH) FinishSearch();
}

BOOL CHost::OnCommand(WPARAM wp, LPARAM lp) {
  if (HIWORD(wp) == BN_CLICKED) {
    if (LOWORD(wp) == ID_SEARCH) { StartSearch(); return TRUE; }
    if (LOWORD(wp) == ID_OPEN) { OpenRecord(); return TRUE; }
  }
  return CWnd::OnCommand(wp, lp);
}

BOOL CHost::OnNotify(WPARAM wp, LPARAM lp, LRESULT* res) {
  auto* nm = (NMHDR*)lp;
  if (nm->idFrom == ID_RESULTS) {
    if (nm->code == LVN_ITEMCHANGED) open.EnableWindow(results.GetSelectedCount() > 0 && found >= 0);
    else if (nm->code == NM_DBLCLK && ((NMITEMACTIVATE*)lp)->iItem >= 0) OpenRecord();
  } else if (nm->idFrom == ID_TABS && nm->code == TCN_SELCHANGE && InRecord()) {
    int t = tabs.GetCurSel(), from = prevTab;
    Rec& r = g_procs[current];
    HWND owner = g_frame->m_hWnd;
    if (t == kReportsTab && from == kMedsTab && !r["missing_field"].empty()) {
      std::wstring q = L"Record not filled: " + W(r["missing_field"]) + L" is missing. Continue anyway?";
      if (Ask(owner, q, MB_YESNO | MB_ICONWARNING) != IDYES) {
        tabs.SetCurSel(from);
        *res = 0;
        return TRUE;
      }
    }
    MaybeSessionWarning(owner);
    LogEvent("tab", {{"proc_no", r["proc_no"]}, {"tab", U(kTabs[t])}});
    ShowTab(t);
    *res = 0;
    return TRUE;
  }
  return CWnd::OnNotify(wp, lp, res);
}

// ---------------------------------------------------------------- splash
class CSplash : public CWnd {
 public:
  CStatic text;
  CProgressCtrl bar;
  ULONGLONG start = 0, total = 0;

 protected:
  afx_msg int OnCreate(LPCREATESTRUCT cs) {
    if (CWnd::OnCreate(cs) == -1) return -1;
    text.Create(L"Connecting to procedure database", WS_CHILD | WS_VISIBLE | SS_CENTER,
                CRect(S(20), S(24), S(400), S(46)), this, 1);
    UseFont(text);
    bar.Create(WS_CHILD | WS_VISIBLE, CRect(S(20), S(56), S(400), S(74)), this, 2);
    bar.SetRange32(0, 100);
    start = GetTickCount64();
    total = g_fast ? 200 : 2000 + (ULONGLONG)(Rand01() * 4000);
    SetTimer(TIMER_SPLASH, 50, nullptr);
    return 0;
  }
  afx_msg void OnTimer(UINT_PTR) {
    ULONGLONG el = GetTickCount64() - start;
    double f = (double)el / (double)total;
    static const wchar_t* steps[] = {L"Connecting to procedure database", L"Loading worklists",
                                     L"Checking report signatures", L"Starting"};
    int si = (std::min)(3, (int)(f * 4));
    text.SetWindowText(steps[si]);
    bar.SetPos((int)(f > 1 ? 100 : f * 100));
    if (el >= total) {
      KillTimer(TIMER_SPLASH);
      ShowMain();
      DestroyWindow();
    }
  }
  void PostNcDestroy() override { delete this; }
  DECLARE_MESSAGE_MAP()
};
BEGIN_MESSAGE_MAP(CSplash, CWnd)
  ON_WM_CREATE()
  ON_WM_TIMER()
END_MESSAGE_MAP()

static void ShowMain() {
  auto* f = new CMainFrame;
  g_frame = f;
  f->Create(nullptr, L"CardioSys \x2014 MFC", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, CRect(0, 0, S(1100), S(720)));
  AfxGetApp()->m_pMainWnd = f;
  f->CenterWindow(CWnd::GetDesktopWindow());
  f->host.GoHome();
  f->ShowWindow(SW_SHOW);
  f->UpdateWindow();
  f->SetForegroundWindow();
  f->host.proc.SetFocus();
}

// ---------------------------------------------------------------- login
class CLogin : public CWnd {
 public:
  CStatic title, l1, l2;
  CEdit user, pass;
  CMFCButton ok;

 protected:
  afx_msg int OnCreate(LPCREATESTRUCT cs) {
    if (CWnd::OnCreate(cs) == -1) return -1;
    const DWORD child = WS_CHILD | WS_VISIBLE;
    title.Create(L"CardioSys \x2014 Cardiology Information System (test build, synthetic data)", child | SS_LEFT,
                 CRect(S(20), S(16), S(450), S(38)), this, ID_TITLE);
    l1.Create(L"User ID", child | SS_LEFT, CRect(S(20), S(54), S(120), S(76)), this, ID_LBL_USER);
    MakeEdit(user, child | WS_TABSTOP | ES_AUTOHSCROLL, CRect(S(120), S(50), S(380), S(76)), this,
                  ID_USER);
    l2.Create(L"Password", child | SS_LEFT, CRect(S(20), S(92), S(120), S(114)), this, ID_LBL_PASS);
    MakeEdit(pass, child | WS_TABSTOP | ES_AUTOHSCROLL | ES_PASSWORD,
                  CRect(S(120), S(88), S(380), S(114)), this, ID_PASS);
    ok.Create(L"Log in", child | WS_TABSTOP | BS_OWNERDRAW, CRect(S(280), S(130), S(380), S(160)), this, IDOK);
    for (CWnd* w : std::initializer_list<CWnd*>{&l1, &user, &l2, &pass, &ok}) UseFont(*w);
    UseFont(title, g_bold);
    user.SetFocus();
    return 0;
  }
  BOOL OnCommand(WPARAM wp, LPARAM lp) override {
    if (LOWORD(wp) == IDOK && HIWORD(wp) == BN_CLICKED) {
      std::wstring u = Trim(GetText(user.m_hWnd)), p = GetText(pass.m_hWnd);
      if (u == L"cardio1" && p == L"Test-1234") {
        LogEvent("login_ok", {{"user", U(u)}});
        auto* sp = new CSplash;
        sp->CreateEx(0, PlainClass(), L"CardioSys \x2014 Loading", WS_POPUP | WS_CAPTION | WS_BORDER,
                     CRect(0, 0, S(420), S(130)), nullptr, 0);
        AfxGetApp()->m_pMainWnd = sp;
        sp->CenterWindow(CWnd::GetDesktopWindow());
        sp->ShowWindow(SW_SHOW);
        DestroyWindow();
      } else {
        LogEvent("login_fail", {{"user", U(u)}});
        Ask(m_hWnd, L"Invalid user ID or password.", MB_OK | MB_ICONERROR);
        pass.SetWindowText(L"");
        pass.SetFocus();
      }
      return TRUE;
    }
    return CWnd::OnCommand(wp, lp);
  }
  void PostNcDestroy() override { delete this; }
  DECLARE_MESSAGE_MAP()
};
BEGIN_MESSAGE_MAP(CLogin, CWnd)
  ON_WM_CREATE()
END_MESSAGE_MAP()

// ---------------------------------------------------------------- app
// CWinApp rather than CWinAppEx: CWinAppEx saves the frame's layout under HKCU on exit, and a
// test target should leave nothing behind.
class CApp : public CWinApp {
 public:
  BOOL InitInstance() override;
};
static CApp theApp;

BOOL CApp::InitInstance() {
  INITCOMMONCONTROLSEX icc{sizeof icc, ICC_WIN95_CLASSES | ICC_TAB_CLASSES | ICC_PROGRESS_CLASS | ICC_BAR_CLASSES};
  InitCommonControlsEx(&icc);
  CWinApp::InitInstance();
  AfxOleInit();
  CMFCVisualManager::SetDefaultManager(RUNTIME_CLASS(CMFCVisualManagerWindows7));

  unsigned seed = (unsigned)std::chrono::system_clock::now().time_since_epoch().count();
  std::wstring data = FindData();
  for (int i = 1; i < __argc; i++) {
    std::wstring a = __wargv[i];
    if (a == L"--chaos" && i + 1 < __argc) g_chaos = _wtof(__wargv[++i]);
    else if (a == L"--seed" && i + 1 < __argc) seed = (unsigned)_wtoi(__wargv[++i]);
    else if (a == L"--data" && i + 1 < __argc) data = __wargv[++i];
    else if (a == L"--fast") g_fast = true;
  }
  g_chaos = (std::min)(1.0, (std::max)(0.0, g_chaos));
  g_rng.seed(seed);
  OpenLog("mfc");
  LogEvent("start", {{"seed", std::to_string(seed)}, {"chaos", std::to_string(g_chaos)},
                     {"pid", std::to_string(GetCurrentProcessId())}, {"mfc", std::to_string(_MFC_VER)}});

  HDC dc = ::GetDC(nullptr);
  g_scale = GetDeviceCaps(dc, LOGPIXELSY) / 96.0;
  ::ReleaseDC(nullptr, dc);
  NONCLIENTMETRICSW ncm{sizeof ncm};
  SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof ncm, &ncm, 0);
  g_font = CreateFontIndirectW(&ncm.lfMessageFont);
  LOGFONTW bold = ncm.lfMessageFont;
  bold.lfWeight = FW_SEMIBOLD;
  g_bold = CreateFontIndirectW(&bold);

  if (data.empty() || !LoadProcedures(data)) {
    MessageBoxW(nullptr, L"Procedure data not found. Start with --data <procedures.csv>.", L"CardioSys",
                MB_OK | MB_ICONERROR);
    return FALSE;
  }

  auto* login = new CLogin;
  if (!login->CreateEx(WS_EX_CONTROLPARENT, PlainClass(), L"CardioSys \x2014 Sign in",
                       WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX, CRect(0, 0, S(470), S(220)), nullptr, 0))
    return FALSE;
  m_pMainWnd = login;
  login->CenterWindow(CWnd::GetDesktopWindow());
  login->ShowWindow(SW_SHOW);
  login->SetForegroundWindow();
  return TRUE;
}
