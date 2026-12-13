// CardioSys (Win32) - test target for winrpa. Synthetic data only.
// Plain Win32 + common controls; built with MinGW g++ (see build.sh).
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#include "core.h"

#include <commctrl.h>
#include <shellapi.h>

#include <algorithm>

// ---------------------------------------------------------------- ids
enum {
  ID_USER = 101, ID_PASS = 102,
  ID_PROC = 201, ID_SEARCH = 202, ID_OPEN = 203, ID_RESULTS = 204,
  ID_BANNER = 205, ID_TABS = 206, ID_CONTENT = 207, ID_DOCS = 208,
  ID_LBL_PROC = 209, ID_STATUS = 210,
  ID_TB = 300, ID_HOME = 301, ID_EXPORT = 302,
  TIMER_SPLASH = 1, TIMER_SEARCH = 2
};

static const wchar_t* kTabs[] = {L"Summary", L"Procedure", L"Haemodynamics", L"Medications", L"Reports"};
static const int kReportsTab = 4, kMedsTab = 3;

// ---------------------------------------------------------------- state
static HINSTANCE g_inst;
static HFONT g_font, g_bold;
static double g_scale = 1.0;
static HWND g_login, g_splash, g_main;
static HWND g_tb, g_lblProc, g_proc, g_search, g_open, g_results, g_status;
static HWND g_banner, g_tabs, g_content, g_docs;
static int g_current = -1, g_prevTab = 0, g_found = -1;
static ULONGLONG g_splashStart = 0, g_splashTotal = 0;
static HWND g_splashBar, g_splashText;
static std::wstring g_pendingQuery;
static bool g_quitOnLoginClose = true;

// --rows N: the worklist is an owner-data (LVS_OWNERDATA) list of N rows. The control holds no
// items; it asks for each visible cell with LVN_GETDISPINFO. --drawn: that answer is an empty
// string and the cells are painted in NM_CUSTOMDRAW, as many older grids do, so neither MSAA,
// UIA nor LVM_GETITEMTEXT can read them.
static int g_rows = 0;
static bool g_drawn = false;
static const int kStatusCol = 6;
struct ListRow { std::wstring cell[6]; int proc; bool signedOff; };
static std::vector<ListRow> g_list;
static std::wstring g_disp;

static int S(int v) { return (int)(v * g_scale + 0.5); }

// ---------------------------------------------------------------- 50,000-row worklist
// Synthetic older procedures (CP-2025-nnnnn) with the real ones placed from row 7,342 on,
// every 450 rows, as in the WPF 20,000-row build.
static std::wstring Pad(int v, int width) {
  std::wstring s = std::to_wstring(v);
  return s.size() < (size_t)width ? std::wstring(width - s.size(), L'0') + s : s;
}
static void BuildList(int n) {
  std::mt19937 rng(7);
  auto pick = [&](int lo, int hi) { return lo + (int)(rng() % (unsigned)(hi - lo)); };
  static const wchar_t* who[] = {L"Dr A. Tan", L"Dr B. Lim", L"Dr C. Ng", L"Dr D. Wong"};
  static const wchar_t* what[] = {L"Coronary angiogram", L"PCI", L"Right heart catheterisation"};
  g_list.reserve((size_t)n);
  size_t next = 0;
  int filler = 0;
  while ((int)g_list.size() < n) {
    bool tail = n - (int)g_list.size() <= (int)(g_procs.size() - next);
    if (next < g_procs.size() && (tail || (int)g_list.size() == 7341 + (int)next * 450)) {
      Rec& r = g_procs[next];
      g_list.push_back({{W(r["proc_no"]), W(r["mrn"]), W(r["patient_name"]), W(r["procedure"]), W(r["proc_date"]),
                         W(r["cardiologist"])}, (int)next, r["signed"] == "Y"});
      next++;
      continue;
    }
    filler++;
    g_list.push_back({{L"CP-2025-" + Pad(filler, 5), L"S" + std::to_wstring(pick(1000000, 9999999)) + L"X",
                       L"Synthetic Patient " + std::to_wstring(filler), what[pick(0, 3)],
                       L"2025-" + Pad(pick(1, 13), 2) + L"-" + Pad(pick(1, 29), 2), who[pick(0, 4)]},
                      -1, pick(0, 2) == 1});
  }
}

// ---------------------------------------------------------------- helpers
static HWND Make(const wchar_t* cls, const wchar_t* text, DWORD style, HWND parent, int id, DWORD ex = 0) {
  HWND h = CreateWindowExW(ex, cls, text, WS_CHILD | WS_VISIBLE | style, 0, 0, 10, 10, parent,
                           (HMENU)(INT_PTR)id, g_inst, nullptr);
  SendMessageW(h, WM_SETFONT, (WPARAM)g_font, TRUE);
  return h;
}
static void ShowGroup(std::initializer_list<HWND> hs, bool show) {
  for (HWND h : hs) ShowWindow(h, show ? SW_SHOW : SW_HIDE);
}
static void AddColumn(HWND lv, int i, const wchar_t* text, int w) {
  LVCOLUMNW c{};
  c.mask = LVCF_TEXT | LVCF_WIDTH;
  c.pszText = (LPWSTR)text;
  c.cx = S(w);
  ListView_InsertColumn(lv, i, &c);
}
static void SetRow(HWND lv, int row, std::initializer_list<std::wstring> cells) {
  int col = 0;
  for (const auto& s : cells) {
    if (col == 0) {
      LVITEMW it{};
      it.mask = LVIF_TEXT;
      it.iItem = row;
      it.pszText = (LPWSTR)s.c_str();
      ListView_InsertItem(lv, &it);
    } else {
      ListView_SetItemText(lv, row, col, (LPWSTR)s.c_str());
    }
    col++;
  }
}
static void CenterOnScreen(HWND h) {
  RECT r; GetWindowRect(h, &r);
  int w = r.right - r.left, ht = r.bottom - r.top;
  SetWindowPos(h, nullptr, (GetSystemMetrics(SM_CXSCREEN) - w) / 2, (GetSystemMetrics(SM_CYSCREEN) - ht) / 2,
               0, 0, SWP_NOSIZE | SWP_NOZORDER);
}

// ---------------------------------------------------------------- main window
static bool InRecord() { return g_current >= 0; }

static void Layout(HWND hwnd) {
  RECT rc; GetClientRect(hwnd, &rc);
  SendMessageW(g_tb, TB_AUTOSIZE, 0, 0);
  RECT tr; GetWindowRect(g_tb, &tr);
  int top = (tr.bottom - tr.top) + S(10);
  int w = rc.right, h = rc.bottom;
  MoveWindow(g_lblProc, S(16), top + S(4), S(100), S(22), TRUE);
  MoveWindow(g_proc, S(118), top, S(200), S(26), TRUE);
  MoveWindow(g_search, S(328), top - S(1), S(90), S(28), TRUE);
  MoveWindow(g_open, S(426), top - S(1), S(90), S(28), TRUE);
  MoveWindow(g_results, S(16), top + S(42), w - S(32), h - top - S(80), TRUE);
  MoveWindow(g_status, S(16), h - S(28), w - S(32), S(20), TRUE);
  MoveWindow(g_banner, S(16), top, w - S(32), S(44), TRUE);
  RECT tabr = {S(16), top + S(52), w - S(16), h - S(36)};
  MoveWindow(g_tabs, tabr.left, tabr.top, tabr.right - tabr.left, tabr.bottom - tabr.top, TRUE);
  RECT inner = {0, 0, tabr.right - tabr.left, tabr.bottom - tabr.top};
  TabCtrl_AdjustRect(g_tabs, FALSE, &inner);
  int ix = tabr.left + inner.left + S(4), iy = tabr.top + inner.top + S(4);
  int iw = inner.right - inner.left - S(8), ih = inner.bottom - inner.top - S(8);
  MoveWindow(g_content, ix, iy, iw, ih, TRUE);
  MoveWindow(g_docs, ix, iy, iw, ih, TRUE);
}

static void ShowTab(int t) {
  Rec& r = g_procs[g_current];
  auto miss = [&](const char* field, const wchar_t* normal) -> std::wstring {
    return r["missing_field"] == field ? L"(not recorded)" : normal;
  };
  std::wstring s;
  switch (t) {
    case 0:
      s = L"Patient:\t\t" + W(r["patient_name"]) + L"\r\nMRN:\t\t" + W(r["mrn"]) + L"\r\nDate of birth:\t" +
          W(r["dob"]) + L"\r\nSex:\t\t" + W(r["sex"]) + L"\r\nAttending:\t" + W(r["cardiologist"]);
      break;
    case 1:
      s = L"Procedure:\t" + W(r["procedure"]) + L"\r\nDate:\t\t" + W(r["proc_date"]) + L"\r\nOperator:\t" +
          W(r["cardiologist"]) + L"\r\nContrast volume:\t" + miss("Contrast volume", L"120 mL") +
          L"\r\nAccess site:\t" + miss("Access site", L"Right radial") + L"\r\nFluoroscopy time:\t" +
          miss("Fluoroscopy time", L"9.4 min");
      break;
    case 2:
      s = L"LVEF:\t\t" + W(r["lvef"]) + L" %\r\nAortic pressure:\t" + W(r["ao_pressure"]) + L" mmHg\r\nLVEDP:\t\t" +
          W(r["lv_edp"]) + L" mmHg\r\nCardiac output:\t" + W(r["cardiac_output"]) + L" L/min";
      break;
    case 3: {
      for (auto& m : Split(r["medications"], ';')) s += L"\x2022 " + W(m) + L"\r\n";
      s += L"\r\nAllergy status:\t" + miss("Allergy status", L"No known drug allergies");
      break;
    }
    default: break;
  }
  bool reports = t == kReportsTab;
  SetWindowTextW(g_content, s.c_str());
  ShowWindow(g_content, reports ? SW_HIDE : SW_SHOW);
  ShowWindow(g_docs, reports ? SW_SHOW : SW_HIDE);
  SendMessageW(g_tb, TB_ENABLEBUTTON, ID_EXPORT, MAKELONG(reports ? TRUE : FALSE, 0));
  g_prevTab = t;
}

static void GoHome() {
  g_current = -1;
  g_found = -1;
  SetWindowTextW(g_proc, L"");
  if (g_rows) {
    ListView_SetItemState(g_results, -1, 0, LVIS_SELECTED | LVIS_FOCUSED);
  } else {
    ListView_DeleteAllItems(g_results);
  }
  EnableWindow(g_open, FALSE);
  ShowGroup({g_banner, g_tabs, g_content, g_docs}, false);
  ShowGroup({g_lblProc, g_proc, g_search, g_open, g_results}, true);
  SendMessageW(g_tb, TB_ENABLEBUTTON, ID_HOME, MAKELONG(FALSE, 0));
  SendMessageW(g_tb, TB_ENABLEBUTTON, ID_EXPORT, MAKELONG(FALSE, 0));
  SetWindowTextW(g_status, L"Ready.");
  SetFocus(g_proc);
}

static void OpenRecord() {
  if (g_found < 0) return;
  g_current = g_found;
  Rec& r = g_procs[g_current];
  LogEvent("open", {{"proc_no", r["proc_no"]}});
  std::wstring banner = W(r["patient_name"]) + L"   MRN " + W(r["mrn"]) + L"   DOB " + W(r["dob"]) + L"   " +
                        W(r["sex"]) + L"\r\n" + W(r["procedure"]) + L"   " + W(r["proc_no"]);
  SetWindowTextW(g_banner, banner.c_str());
  ListView_DeleteAllItems(g_docs);
  SetRow(g_docs, 0, {L"Catheterisation report", L"PDF", r["signed"] == "Y" ? L"Signed" : L"Draft"});
  SetRow(g_docs, 1, {L"Consent form", L"Scan", L"Filed"});
  ShowGroup({g_lblProc, g_proc, g_search, g_open, g_results}, false);
  ShowGroup({g_banner, g_tabs}, true);
  TabCtrl_SetCurSel(g_tabs, 0);
  ShowTab(0);
  SendMessageW(g_tb, TB_ENABLEBUTTON, ID_HOME, MAKELONG(TRUE, 0));
  SetWindowTextW(g_status, (L"Opened " + W(r["proc_no"])).c_str());
  SetFocus(g_tabs);
}

static void StartSearch(HWND hwnd) {
  std::wstring q = Trim(GetText(g_proc));
  if (q.empty()) return;
  LogEvent("search", {{"proc_no", U(q)}});
  g_pendingQuery = q;
  if (g_rows) {
    ListView_SetItemState(g_results, -1, 0, LVIS_SELECTED | LVIS_FOCUSED);
  } else {
    ListView_DeleteAllItems(g_results);
  }
  g_found = -1;
  EnableWindow(g_open, FALSE);
  EnableWindow(g_search, FALSE);
  SetWindowTextW(g_status, L"Searching\x2026");
  int ms = g_fast ? 50 : 300 + (int)(Rand01() * 900);
  SetTimer(hwnd, TIMER_SEARCH, ms, nullptr);
}

static void FinishSearch(HWND hwnd) {
  KillTimer(hwnd, TIMER_SEARCH);
  EnableWindow(g_search, TRUE);
  int i = FindProc(g_pendingQuery);
  if (i < 0) {
    SetWindowTextW(g_status, L"No match.");
    Ask(hwnd, L"No procedure found for " + g_pendingQuery + L".", MB_OK | MB_ICONWARNING);
    SetFocus(g_proc);
    return;
  }
  if (g_rows) {
    // Neither selects nor scrolls: the user (or the robot) has to go to the row.
    for (size_t k = 0; k < g_list.size(); k++)
      if (g_list[k].proc == i) {
        SetWindowTextW(g_status, (L"Found at row " + std::to_wstring(k + 1) + L". Select it, then Open.").c_str());
        return;
      }
  }
  g_found = i;
  Rec& r = g_procs[i];
  SetRow(g_results, 0, {W(r["proc_no"]), W(r["mrn"]), W(r["patient_name"]), W(r["procedure"]), W(r["proc_date"]),
                        W(r["cardiologist"])});
  SetWindowTextW(g_status, L"1 procedure found.");
}

static void TryExport(HWND hwnd) {
  if (!InRecord() || g_prevTab != kReportsTab) return;
  Rec& r = g_procs[g_current];
  if (r["signed"] != "Y" && Ask(hwnd, L"Unsigned report. Export a draft copy?", MB_YESNO | MB_ICONQUESTION) != IDYES)
    return;
  MaybeSessionWarning(hwnd);
  SaveReport(hwnd, g_procs[g_current]);
}

// The owner-data list's questions: what is in this cell, where is this text, how to paint it.
static LRESULT ListNotify(LPARAM lp) {
  auto* nm = (NMHDR*)lp;
  switch (nm->code) {
    case LVN_GETDISPINFOW: {
      auto& it = ((NMLVDISPINFOW*)lp)->item;
      if ((it.mask & LVIF_TEXT) && it.iItem >= 0 && it.iItem < (int)g_list.size()) {
        g_disp = g_drawn || it.iSubItem >= kStatusCol ? L"" : g_list[(size_t)it.iItem].cell[it.iSubItem];
        it.pszText = &g_disp[0];
      }
      return 0;
    }
    case LVN_ODFINDITEMW: {
      auto* f = (NMLVFINDITEMW*)lp;
      if (g_drawn || !(f->lvfi.flags & (LVFI_STRING | LVFI_PARTIAL)) || !f->lvfi.psz) return -1;
      std::wstring q = f->lvfi.psz;
      for (size_t k = (size_t)(std::max)(0, f->iStart); k < g_list.size(); k++) {
        const std::wstring& c = g_list[k].cell[0];
        if (f->lvfi.flags & LVFI_PARTIAL ? c.compare(0, q.size(), q) == 0 : c == q) return (LRESULT)k;
      }
      return -1;
    }
    case LVN_ITEMCHANGED: {
      int k = ListView_GetNextItem(g_results, -1, LVNI_SELECTED);
      g_found = k >= 0 ? g_list[(size_t)k].proc : -1;
      EnableWindow(g_open, g_found >= 0);
      // With --drawn the status bar gives the row only: the text has to be read off the screen.
      if (k >= 0)
        SetWindowTextW(g_status, (L"Selected " + (g_drawn ? L"row " + std::to_wstring(k + 1)
                                                         : g_list[(size_t)k].cell[0]) + L".").c_str());
      return 0;
    }
    case NM_DBLCLK:
      if (g_found >= 0) OpenRecord();
      return 0;
    case NM_CUSTOMDRAW: {
      auto* cd = (NMLVCUSTOMDRAW*)lp;
      switch (cd->nmcd.dwDrawStage) {
        case CDDS_PREPAINT: return CDRF_NOTIFYITEMDRAW;
        case CDDS_ITEMPREPAINT: return CDRF_NOTIFYSUBITEMDRAW;
        case CDDS_ITEMPREPAINT | CDDS_SUBITEM: {
          int row = (int)cd->nmcd.dwItemSpec, col = cd->iSubItem;
          if (row < 0 || row >= (int)g_list.size() || (!g_drawn && col != kStatusCol)) return CDRF_DODEFAULT;
          RECT rc;
          ListView_GetSubItemRect(g_results, row, col, col == 0 ? LVIR_LABEL : LVIR_BOUNDS, &rc);
          bool sel = ListView_GetItemState(g_results, row, LVIS_SELECTED) != 0;
          HDC dc = cd->nmcd.hdc;
          FillRect(dc, &rc, GetSysColorBrush(sel ? COLOR_HIGHLIGHT : COLOR_WINDOW));
          if (col == kStatusCol) {
            // Signed is a green dot, draft an amber one; nothing but pixels says so.
            HBRUSH b = CreateSolidBrush(g_list[(size_t)row].signedOff ? RGB(46, 125, 50) : RGB(230, 145, 0));
            HGDIOBJ ob = SelectObject(dc, b), op = SelectObject(dc, GetStockObject(NULL_PEN));
            int d = (rc.bottom - rc.top) * 6 / 10, cy = (rc.top + rc.bottom) / 2;
            Ellipse(dc, rc.left + S(8), cy - d / 2, rc.left + S(8) + d, cy - d / 2 + d);
            SelectObject(dc, ob); SelectObject(dc, op);
            DeleteObject(b);
          } else {
            SetBkMode(dc, TRANSPARENT);
            SetTextColor(dc, GetSysColor(sel ? COLOR_HIGHLIGHTTEXT : COLOR_WINDOWTEXT));
            rc.left += S(6);
            DrawTextW(dc, g_list[(size_t)row].cell[col].c_str(), -1, &rc,
                      DT_SINGLELINE | DT_VCENTER | DT_END_ELLIPSIS | DT_NOPREFIX);
          }
          return CDRF_SKIPDEFAULT;
        }
      }
      return CDRF_DODEFAULT;
    }
  }
  return 0;
}

static LRESULT CALLBACK MainProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_CREATE: {
      g_tb = CreateWindowExW(0, TOOLBARCLASSNAMEW, nullptr,
                             WS_CHILD | WS_VISIBLE | TBSTYLE_FLAT | TBSTYLE_LIST | CCS_TOP, 0, 0, 0, 0, hwnd,
                             (HMENU)ID_TB, g_inst, nullptr);
      SendMessageW(g_tb, TB_BUTTONSTRUCTSIZE, sizeof(TBBUTTON), 0);
      SendMessageW(g_tb, WM_SETFONT, (WPARAM)g_font, TRUE);
      SendMessageW(g_tb, TB_SETEXTENDEDSTYLE, 0, TBSTYLE_EX_MIXEDBUTTONS);
      TBBUTTON b[3] = {};
      b[0].iBitmap = I_IMAGENONE; b[0].idCommand = ID_HOME; b[0].fsStyle = BTNS_AUTOSIZE | BTNS_SHOWTEXT;
      b[0].iString = (INT_PTR)L"\x2302 Home";
      b[1].iBitmap = 0; b[1].fsStyle = BTNS_SEP;
      b[2].iBitmap = I_IMAGENONE; b[2].idCommand = ID_EXPORT; b[2].fsStyle = BTNS_AUTOSIZE | BTNS_SHOWTEXT;
      b[2].iString = (INT_PTR)L"Export PDF";
      SendMessageW(g_tb, TB_ADDBUTTONSW, 3, (LPARAM)b);
      g_lblProc = Make(L"STATIC", L"Procedure no.", SS_LEFT, hwnd, ID_LBL_PROC);
      g_proc = Make(L"EDIT", L"", WS_TABSTOP | ES_AUTOHSCROLL | WS_BORDER, hwnd, ID_PROC);
      SendMessageW(g_proc, EM_SETCUEBANNER, TRUE, (LPARAM)L"CP-2026-0001");
      g_search = Make(L"BUTTON", L"Search", WS_TABSTOP | BS_PUSHBUTTON, hwnd, ID_SEARCH);
      g_open = Make(L"BUTTON", L"Open", WS_TABSTOP | BS_PUSHBUTTON | WS_DISABLED, hwnd, ID_OPEN);
      g_results = Make(WC_LISTVIEWW, L"", WS_TABSTOP | LVS_REPORT | LVS_SINGLESEL | LVS_SHOWSELALWAYS | WS_BORDER |
                       (g_rows ? LVS_OWNERDATA : 0), hwnd, ID_RESULTS);
      ListView_SetExtendedListViewStyle(g_results, LVS_EX_FULLROWSELECT | LVS_EX_GRIDLINES | LVS_EX_DOUBLEBUFFER);
      const wchar_t* cols[] = {L"Procedure no.", L"MRN", L"Patient", L"Procedure", L"Date", L"Cardiologist"};
      int widths[] = {120, 100, 160, 220, 100, 130};
      for (int i = 0; i < 6; i++) AddColumn(g_results, i, cols[i], widths[i]);
      if (g_rows) {
        AddColumn(g_results, kStatusCol, L"Status", 60);
        ListView_SetItemCountEx(g_results, g_rows, LVSICF_NOINVALIDATEALL);
      }
      g_status = Make(L"STATIC", L"Ready.", SS_LEFT, hwnd, ID_STATUS);
      g_banner = Make(L"STATIC", L"", SS_LEFT | SS_SUNKEN, hwnd, ID_BANNER);
      SendMessageW(g_banner, WM_SETFONT, (WPARAM)g_bold, TRUE);
      g_tabs = Make(WC_TABCONTROLW, L"", WS_TABSTOP | WS_CLIPSIBLINGS, hwnd, ID_TABS);
      for (int i = 0; i < 5; i++) {
        TCITEMW ti{};
        ti.mask = TCIF_TEXT;
        ti.pszText = (LPWSTR)kTabs[i];
        TabCtrl_InsertItem(g_tabs, i, &ti);
      }
      g_content = Make(L"EDIT", L"", ES_MULTILINE | ES_READONLY | WS_VSCROLL, hwnd, ID_CONTENT);
      g_docs = Make(WC_LISTVIEWW, L"", LVS_REPORT | LVS_SINGLESEL | WS_BORDER, hwnd, ID_DOCS);
      ListView_SetExtendedListViewStyle(g_docs, LVS_EX_FULLROWSELECT | LVS_EX_GRIDLINES);
      AddColumn(g_docs, 0, L"Document", 260);
      AddColumn(g_docs, 1, L"Type", 100);
      AddColumn(g_docs, 2, L"Status", 120);
      SetWindowPos(g_content, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
      SetWindowPos(g_docs, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
      return 0;
    }
    case WM_SIZE:
      Layout(hwnd);
      return 0;
    case WM_TIMER:
      if (wp == TIMER_SEARCH) FinishSearch(hwnd);
      return 0;
    case WM_COMMAND:
      switch (LOWORD(wp)) {
        case IDOK: {
          HWND f = GetFocus();
          if (f == g_proc) StartSearch(hwnd);
          else if (f == g_results && g_found >= 0) OpenRecord();
          return 0;
        }
        case ID_SEARCH: StartSearch(hwnd); return 0;
        case ID_OPEN: OpenRecord(); return 0;
        case ID_HOME:
          if (InRecord()) { LogEvent("home"); GoHome(); }
          return 0;
        case ID_EXPORT: TryExport(hwnd); return 0;
      }
      break;
    case WM_NOTIFY: {
      auto* nm = (NMHDR*)lp;
      if (nm->idFrom == ID_RESULTS && g_rows) {
        return ListNotify(lp);
      } else if (nm->idFrom == ID_RESULTS) {
        if (nm->code == LVN_ITEMCHANGED) {
          EnableWindow(g_open, ListView_GetSelectedCount(g_results) > 0);
        } else if (nm->code == NM_DBLCLK && ((NMITEMACTIVATE*)lp)->iItem >= 0) {
          OpenRecord();
        }
      } else if (nm->idFrom == ID_TABS && nm->code == TCN_SELCHANGE && InRecord()) {
        int t = TabCtrl_GetCurSel(g_tabs), from = g_prevTab;
        Rec& r = g_procs[g_current];
        if (t == kReportsTab && from == kMedsTab && !r["missing_field"].empty()) {
          std::wstring q = L"Record not filled: " + W(r["missing_field"]) + L" is missing. Continue anyway?";
          if (Ask(hwnd, q, MB_YESNO | MB_ICONWARNING) != IDYES) {
            TabCtrl_SetCurSel(g_tabs, from);
            return 0;
          }
        }
        MaybeSessionWarning(hwnd);
        LogEvent("tab", {{"proc_no", r["proc_no"]}, {"tab", U(kTabs[t])}});
        ShowTab(t);
      }
      break;
    }
    case WM_CTLCOLORSTATIC:
      if ((HWND)lp == g_banner) {
        SetBkColor((HDC)wp, RGB(255, 255, 255));
        SetTextColor((HDC)wp, RGB(18, 53, 91));
        return (LRESULT)GetStockObject(WHITE_BRUSH);
      }
      break;
    case WM_DESTROY:
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

static void ShowMain() {
  g_main = CreateWindowExW(WS_EX_CONTROLPARENT, L"CardioSysMain", L"CardioSys \x2014 Win32",
                           WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, CW_USEDEFAULT, CW_USEDEFAULT, S(1100), S(720),
                           nullptr, nullptr, g_inst, nullptr);
  CenterOnScreen(g_main);
  GoHome();
  ShowWindow(g_main, SW_SHOW);
  SetForegroundWindow(g_main);
  SetFocus(g_proc);
}

// ---------------------------------------------------------------- splash
static LRESULT CALLBACK SplashProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_CREATE:
      g_splashText = Make(L"STATIC", L"Connecting to procedure database", SS_CENTER, hwnd, 1);
      g_splashBar = Make(PROGRESS_CLASSW, L"", 0, hwnd, 2);
      MoveWindow(g_splashText, S(20), S(24), S(380), S(22), TRUE);
      MoveWindow(g_splashBar, S(20), S(56), S(380), S(18), TRUE);
      SendMessageW(g_splashBar, PBM_SETRANGE32, 0, 100);
      g_splashStart = GetTickCount64();
      g_splashTotal = g_fast ? 300 : 2000 + (ULONGLONG)(Rand01() * 4000);
      SetTimer(hwnd, TIMER_SPLASH, 50, nullptr);
      return 0;
    case WM_TIMER: {
      ULONGLONG el = GetTickCount64() - g_splashStart;
      double f = (double)el / (double)g_splashTotal;
      static const wchar_t* steps[] = {L"Connecting to procedure database", L"Loading worklists",
                                       L"Checking report signatures", L"Starting"};
      int si = (int)(f * 4); if (si > 3) si = 3;
      SetWindowTextW(g_splashText, steps[si]);
      SendMessageW(g_splashBar, PBM_SETPOS, (WPARAM)(f > 1 ? 100 : f * 100), 0);
      if (el >= g_splashTotal) {
        KillTimer(hwnd, TIMER_SPLASH);
        ShowMain();
        DestroyWindow(hwnd);
      }
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

// ---------------------------------------------------------------- login
static LRESULT CALLBACK LoginProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  static HWND user, pass;
  switch (msg) {
    case WM_CREATE: {
      HWND t = Make(L"STATIC", L"CardioSys \x2014 Cardiology Information System (test build, synthetic data)", SS_LEFT,
                    hwnd, 10);
      SendMessageW(t, WM_SETFONT, (WPARAM)g_bold, TRUE);
      HWND l1 = Make(L"STATIC", L"User ID", SS_LEFT, hwnd, 11);
      user = Make(L"EDIT", L"", WS_TABSTOP | ES_AUTOHSCROLL | WS_BORDER, hwnd, ID_USER);
      HWND l2 = Make(L"STATIC", L"Password", SS_LEFT, hwnd, 12);
      pass = Make(L"EDIT", L"", WS_TABSTOP | ES_AUTOHSCROLL | ES_PASSWORD | WS_BORDER, hwnd, ID_PASS);
      HWND ok = Make(L"BUTTON", L"Log in", WS_TABSTOP | BS_DEFPUSHBUTTON, hwnd, IDOK);
      MoveWindow(t, S(20), S(16), S(420), S(22), TRUE);
      MoveWindow(l1, S(20), S(54), S(100), S(22), TRUE);
      MoveWindow(user, S(120), S(50), S(260), S(26), TRUE);
      MoveWindow(l2, S(20), S(92), S(100), S(22), TRUE);
      MoveWindow(pass, S(120), S(88), S(260), S(26), TRUE);
      MoveWindow(ok, S(280), S(130), S(100), S(30), TRUE);
      SetFocus(user);
      return 0;
    }
    case WM_COMMAND:
      if (LOWORD(wp) == IDOK) {
        std::wstring u = Trim(GetText(user)), p = GetText(pass);
        if (u == L"cardio1" && p == L"Test-1234") {
          LogEvent("login_ok", {{"user", U(u)}});
          g_quitOnLoginClose = false;
          g_splash = CreateWindowExW(0, L"CardioSysSplash", L"CardioSys \x2014 Loading", WS_POPUP | WS_CAPTION | WS_BORDER,
                                     0, 0, S(420), S(130), nullptr, nullptr, g_inst, nullptr);
          CenterOnScreen(g_splash);
          ShowWindow(g_splash, SW_SHOW);
          DestroyWindow(hwnd);
        } else {
          LogEvent("login_fail", {{"user", U(u)}});
          Ask(hwnd, L"Invalid user ID or password.", MB_OK | MB_ICONERROR);
          SetWindowTextW(pass, L"");
          SetFocus(pass);
        }
        return 0;
      }
      if (LOWORD(wp) == IDCANCEL) { DestroyWindow(hwnd); return 0; }
      break;
    case WM_CLOSE:
      DestroyWindow(hwnd);
      return 0;
    case WM_DESTROY:
      if (g_quitOnLoginClose) PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

// ---------------------------------------------------------------- entry
static void Register(const wchar_t* name, WNDPROC proc) {
  WNDCLASSEXW wc{sizeof wc};
  wc.lpfnWndProc = proc;
  wc.hInstance = g_inst;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
  wc.lpszClassName = name;
  wc.hIcon = LoadIcon(nullptr, IDI_APPLICATION);
  RegisterClassExW(&wc);
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, PWSTR, int) {
  g_inst = inst;
  CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  INITCOMMONCONTROLSEX icc{sizeof icc, ICC_WIN95_CLASSES | ICC_TAB_CLASSES | ICC_PROGRESS_CLASS | ICC_BAR_CLASSES};
  InitCommonControlsEx(&icc);

  int argc = 0;
  LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  unsigned seed = (unsigned)std::chrono::system_clock::now().time_since_epoch().count();
  std::wstring data = FindData();
  for (int i = 1; i < argc; i++) {
    std::wstring a = argv[i];
    if (a == L"--chaos" && i + 1 < argc) g_chaos = _wtof(argv[++i]);
    else if (a == L"--seed" && i + 1 < argc) seed = (unsigned)_wtoi(argv[++i]);
    else if (a == L"--data" && i + 1 < argc) data = argv[++i];
    else if (a == L"--fast") g_fast = true;
    else if (a == L"--rows" && i + 1 < argc) g_rows = (std::max)(0, _wtoi(argv[++i]));
    else if (a == L"--drawn") g_drawn = true;
  }
  LocalFree(argv);
  if (g_chaos < 0) g_chaos = 0;
  if (g_chaos > 1) g_chaos = 1;
  g_rng.seed(seed);

  OpenLog("win32");
  LogEvent("start", {{"seed", std::to_string(seed)}, {"chaos", std::to_string(g_chaos)},
                     {"pid", std::to_string(GetCurrentProcessId())}});

  HDC dc = GetDC(nullptr);
  g_scale = GetDeviceCaps(dc, LOGPIXELSY) / 96.0;
  ReleaseDC(nullptr, dc);
  NONCLIENTMETRICSW ncm{sizeof ncm};
  SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof ncm, &ncm, 0);
  g_font = CreateFontIndirectW(&ncm.lfMessageFont);
  LOGFONTW bold = ncm.lfMessageFont;
  bold.lfWeight = FW_SEMIBOLD;
  g_bold = CreateFontIndirectW(&bold);

  Register(L"CardioSysLogin", LoginProc);
  Register(L"CardioSysSplash", SplashProc);
  Register(L"CardioSysMain", MainProc);

  if (data.empty() || !LoadProcedures(data)) {
    MessageBoxW(nullptr, L"Procedure data not found. Start with --data <procedures.csv>.", L"CardioSys",
                MB_OK | MB_ICONERROR);
    return 1;
  }

  if (g_rows) {
    g_rows = (std::max)(g_rows, (int)g_procs.size());
    BuildList(g_rows);
  }

  g_login = CreateWindowExW(WS_EX_CONTROLPARENT, L"CardioSysLogin", L"CardioSys \x2014 Sign in",
                            WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX, 0, 0, S(470), S(220), nullptr,
                            nullptr, g_inst, nullptr);
  CenterOnScreen(g_login);
  ShowWindow(g_login, SW_SHOW);
  SetForegroundWindow(g_login);

  MSG m;
  while (GetMessageW(&m, nullptr, 0, 0) > 0) {
    HWND active = GetActiveWindow();
    if (active && (active == g_login || active == g_main) && IsDialogMessageW(active, &m)) continue;
    TranslateMessage(&m);
    DispatchMessageW(&m);
  }
  CoUninitialize();
  return 0;
}
