// CardioSys (ATL) - test target for winrpa. Synthetic data only.
// A plain Win32 frame whose whole client area is an ActiveX control hosted by ATL: CAxWindow
// ("AtlAxWin140") around Shell.Explorer, which is how C++ line-of-business apps have embedded web
// pages since the late 1990s. The page is ../mshtml/page/index.html, the same one the WinForms
// WebBrowser build shows, and the host gives it the same window.external through a hand-written
// IDispatch. What differs for winrpa: there is no .NET in the process, the control sits inside
// ATL's own container window, and the message boxes and Save As are called straight from C++.
// Built with Visual C++ (build.cmd).
#include "../win32/core.h"

#include <atlbase.h>
#include <atlwin.h>
#include <commctrl.h>
#include <exdisp.h>
#include <exdispid.h>
#include <mshtmhst.h>
#include <shellapi.h>

#include <algorithm>

static std::wstring g_data, g_page;
class MainWindow;
static MainWindow* g_win = nullptr;

enum { ID_STATUS = 210, ID_WEB = 220, ID_EXIT = 301, ID_ABOUT = 302 };

static std::string RecordJson(const Rec& r) {
  std::string o = "{";
  for (auto& kv : r) {
    if (o.size() > 1) o += ",";
    o += "\"" + JsonEsc(kv.first) + "\":\"" + JsonEsc(kv.second) + "\"";
  }
  return o + "}";
}

// The page passes its log details as a flat JSON object. Only values written by app.js arrive
// here, so this reads strings and bare numbers and nothing nested.
static std::vector<std::pair<std::string, std::string>> FlatJson(const std::string& s) {
  std::vector<std::pair<std::string, std::string>> out;
  size_t i = 0;
  auto str = [&]() {
    std::string v;
    for (i++; i < s.size() && s[i] != '"'; i++) {
      if (s[i] != '\\' || i + 1 >= s.size()) { v += s[i]; continue; }
      char c = s[++i];
      if (c == 'u' && i + 4 < s.size()) {
        v += U(std::wstring(1, (wchar_t)std::stoi(s.substr(i + 1, 4), nullptr, 16)));
        i += 4;
      } else {
        v += c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c;
      }
    }
    i++;
    return v;
  };
  while ((i = s.find('"', i)) != std::string::npos) {
    std::string key = str(), val;
    if ((i = s.find(':', i)) == std::string::npos) break;
    i = s.find_first_not_of(" ", i + 1);
    if (i == std::string::npos) break;
    if (s[i] == '"') val = str();
    else while (i < s.size() && s[i] != ',' && s[i] != '}') val += s[i++];
    out.push_back({key, val});
  }
  return out;
}

// ---------------------------------------------------------------- window.external
// Late-bound, as MSHTML calls it: names to numbers, then Invoke. The window outlives the page,
// so reference counting is not needed.
class Bridge : public IDispatch {
 public:
  STDMETHOD(QueryInterface)(REFIID iid, void** out) override {
    if (iid == IID_IUnknown || iid == IID_IDispatch) { *out = this; return S_OK; }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  STDMETHOD_(ULONG, AddRef)() override { return 2; }
  STDMETHOD_(ULONG, Release)() override { return 1; }
  STDMETHOD(GetTypeInfoCount)(UINT* n) override { *n = 0; return S_OK; }
  STDMETHOD(GetTypeInfo)(UINT, LCID, ITypeInfo**) override { return E_NOTIMPL; }
  STDMETHOD(GetIDsOfNames)(REFIID, LPOLESTR* names, UINT n, LCID, DISPID* ids) override {
    static const wchar_t* kNames[] = {L"config", L"rand", L"log", L"find", L"login", L"message", L"save"};
    for (UINT i = 0; i < n; i++) ids[i] = DISPID_UNKNOWN;
    for (int k = 0; k < 7; k++)
      if (n && _wcsicmp(names[0], kNames[k]) == 0) { ids[0] = k + 1; return S_OK; }
    return DISP_E_UNKNOWNNAME;
  }
  STDMETHOD(Invoke)(DISPID id, REFIID, LCID, WORD, DISPPARAMS* p, VARIANT* res, EXCEPINFO*, UINT*) override;
};
static Bridge g_bridge;

// ---------------------------------------------------------------- main window
class MainWindow : public CWindowImpl<MainWindow, CWindow, CFrameWinTraits>,
                   public IDispEventImpl<ID_WEB, MainWindow, &DIID_DWebBrowserEvents2, &LIBID_SHDocVw, 1, 1> {
 public:
  DECLARE_WND_CLASS_EX(L"CardioSysAtl", 0, COLOR_WINDOW)

  BEGIN_MSG_MAP(MainWindow)
    MESSAGE_HANDLER(WM_CREATE, OnCreate)
    MESSAGE_HANDLER(WM_SIZE, OnSize)
    MESSAGE_HANDLER(WM_SETFOCUS, OnFocus)
    MESSAGE_HANDLER(WM_DESTROY, OnDestroy)
    COMMAND_ID_HANDLER(ID_EXIT, OnExit)
    COMMAND_ID_HANDLER(ID_ABOUT, OnAbout)
  END_MSG_MAP()

  BEGIN_SINK_MAP(MainWindow)
    SINK_ENTRY_EX(ID_WEB, DIID_DWebBrowserEvents2, DISPID_TITLECHANGE, OnTitle)
  END_SINK_MAP()

  CAxWindow web;
  HWND status = nullptr;

  void SetStatus(const std::wstring& s) { ::SetWindowTextW(status, s.c_str()); }

  LRESULT OnCreate(UINT, WPARAM, LPARAM, BOOL&) {
    status = CreateWindowExW(0, STATUSCLASSNAMEW, L"", WS_CHILD | WS_VISIBLE | SBARS_SIZEGRIP, 0, 0, 0, 0, m_hWnd,
                             (HMENU)(INT_PTR)ID_STATUS, _AtlBaseModule.GetModuleInstance(), nullptr);
    RECT rc{0, 0, 10, 10};
    web.Create(m_hWnd, rc, nullptr, WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN, 0, ID_WEB);
    CComPtr<IUnknown> ctl;
    HRESULT hr = web.CreateControlEx(L"Shell.Explorer", nullptr, nullptr, &ctl);
    CComQIPtr<IWebBrowser2> browser(ctl);
    if (FAILED(hr) || !browser) {
      MessageBoxW(L"The web browser control could not be created.", L"CardioSys", MB_OK | MB_ICONERROR);
      return -1;
    }
    web.SetExternalDispatch(&g_bridge);
    CComPtr<IAxWinAmbientDispatch> host;
    if (SUCCEEDED(web.QueryHost(&host)) && host) {
      host->put_AllowContextMenu(VARIANT_FALSE);
      host->put_DocHostFlags(DOCHOSTUIFLAG_NO3DBORDER | DOCHOSTUIFLAG_DPI_AWARE | DOCHOSTUIFLAG_THEME);
    }
    control_ = ctl;
    DispEventAdvise(control_);
    SetStatus(L"Connected \x00B7 " + std::to_wstring(g_procs.size()) + L" procedures \x00B7 synthetic data");
    CComVariant url(g_page.c_str()), none;
    browser->Navigate2(&url, &none, &none, &none, &none);
    return 0;
  }
  LRESULT OnSize(UINT, WPARAM, LPARAM, BOOL&) {
    ::SendMessageW(status, WM_SIZE, 0, 0);
    RECT c, s;
    GetClientRect(&c);
    ::GetWindowRect(status, &s);
    web.MoveWindow(0, 0, c.right, (std::max)(0L, c.bottom - (s.bottom - s.top)));
    return 0;
  }
  LRESULT OnFocus(UINT, WPARAM, LPARAM, BOOL&) { web.SetFocus(); return 0; }
  LRESULT OnDestroy(UINT, WPARAM, LPARAM, BOOL&) {
    if (control_) DispEventUnadvise(control_);
    control_.Release();
    PostQuitMessage(0);
    return 0;
  }
  LRESULT OnExit(WORD, WORD, HWND, BOOL&) { DestroyWindow(); return 0; }
  LRESULT OnAbout(WORD, WORD, HWND, BOOL&) {
    MessageBoxW(L"CardioSys ATL test build. Synthetic data only.", L"About CardioSys", MB_OK);
    return 0;
  }
  void __stdcall OnTitle(BSTR title) {
    if (title && *title) SetWindowTextW(title);
  }

 private:
  CComPtr<IUnknown> control_;
};

static std::wstring Arg(DISPPARAMS* p, UINT k) {  // k-th argument; COM passes them last first
  if (k >= p->cArgs) return L"";
  CComVariant v;
  if (FAILED(v.ChangeType(VT_BSTR, &p->rgvarg[p->cArgs - 1 - k])) || !v.bstrVal) return L"";
  return v.bstrVal;
}

STDMETHODIMP Bridge::Invoke(DISPID id, REFIID, LCID, WORD, DISPPARAMS* p, VARIANT* res, EXCEPINFO*, UINT*) {
  CComVariant out;
  switch (id) {
    case 1: {
      char chaos[32];
      std::snprintf(chaos, sizeof chaos, "%.4f", g_chaos);
      out = W(std::string("{\"fast\":") + (g_fast ? "true" : "false") + ",\"chaos\":" + chaos +
              ",\"dataOk\":" + (g_procs.empty() ? "false" : "true") + ",\"dataPath\":\"" + JsonEsc(U(g_data)) +
              "\",\"build\":\"ATL\"}").c_str();
      break;
    }
    case 2: out = Rand01(); break;
    case 3: LogEvent(U(Arg(p, 0)).c_str(), FlatJson(U(Arg(p, 1)))); break;
    case 4: {
      int i = FindProc(Arg(p, 0));
      out = i < 0 ? L"" : W(RecordJson(g_procs[i])).c_str();
      break;
    }
    case 5: {
      std::wstring user = Arg(p, 0);
      bool ok = user == L"cardio1" && Arg(p, 1) == L"Test-1234";
      LogEvent(ok ? "login_ok" : "login_fail", {{"user", U(user)}});
      if (ok) g_win->SetStatus(L"Signed in: " + user);
      else Ask(g_win->m_hWnd, L"Invalid user ID or password.", MB_OK | MB_ICONERROR);
      out = ok;
      break;
    }
    case 6:
      Ask(g_win->m_hWnd, Arg(p, 0), MB_OK | MB_ICONINFORMATION);
      out = L"OK";
      break;
    case 7: {
      int i = FindProc(Arg(p, 0));
      std::wstring path = i < 0 ? L"" : SaveReport(g_win->m_hWnd, g_procs[i]);
      if (!path.empty()) g_win->SetStatus(L"Saved " + path.substr(path.find_last_of(L"\\/") + 1));
      out = path.c_str();
      break;
    }
    default: return DISP_E_MEMBERNOTFOUND;
  }
  return res ? out.Detach(res) : S_OK;
}

class CardioModule : public CAtlExeModuleT<CardioModule> {};
static CardioModule g_module;

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
  OleInitialize(nullptr);
  AtlAxWinInit();
  INITCOMMONCONTROLSEX icc{sizeof icc, ICC_WIN95_CLASSES | ICC_BAR_CLASSES};
  InitCommonControlsEx(&icc);

  int argc = 0;
  LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  unsigned seed = (unsigned)std::chrono::system_clock::now().time_since_epoch().count();
  g_data = FindData();
  g_page = FindUp(L"mshtml\\page\\index.html");
  for (int i = 1; i < argc; i++) {
    std::wstring a = argv[i];
    if (a == L"--chaos" && i + 1 < argc) g_chaos = (std::min)(1.0, (std::max)(0.0, _wtof(argv[++i])));
    else if (a == L"--seed" && i + 1 < argc) seed = (unsigned)_wtoi(argv[++i]);
    else if (a == L"--data" && i + 1 < argc) g_data = argv[++i];
    else if (a == L"--fast") g_fast = true;
  }
  LocalFree(argv);
  g_rng.seed(seed);
  OpenLog("atl");
  LogEvent("start", {{"seed", std::to_string(seed)}, {"chaos", std::to_string(g_chaos)}, {"build", "atl"},
                     {"pid", std::to_string(GetCurrentProcessId())}});
  LoadProcedures(g_data);
  if (g_page.empty()) {
    MessageBoxW(nullptr, L"Cannot find ../mshtml/page/index.html next to this build.", L"CardioSys", MB_OK);
    return 1;
  }

  HMENU menu = CreateMenu(), file = CreatePopupMenu(), help = CreatePopupMenu();
  AppendMenuW(file, MF_STRING, ID_EXIT, L"E&xit");
  AppendMenuW(help, MF_STRING, ID_ABOUT, L"&About CardioSys");
  AppendMenuW(menu, MF_POPUP, (UINT_PTR)file, L"&File");
  AppendMenuW(menu, MF_POPUP, (UINT_PTR)help, L"&Help");

  MainWindow win;
  g_win = &win;
  RECT work;
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  int w = (std::min)(1180L, work.right - work.left), h = (std::min)(780L, work.bottom - work.top);
  RECT at{work.left + (work.right - work.left - w) / 2, work.top + (work.bottom - work.top - h) / 2, 0, 0};
  at.right = at.left + w;
  at.bottom = at.top + h;
  if (!win.Create(nullptr, at, L"CardioSys \x2014 Sign in", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, 0, menu)) return 1;
  win.ShowWindow(SW_SHOW);
  SetForegroundWindow(win);

  MSG m;
  while (GetMessageW(&m, nullptr, 0, 0) > 0) {
    // Keys go to the control first, so that Tab, Enter and Backspace work in the page.
    if (m.message >= WM_KEYFIRST && m.message <= WM_KEYLAST && win.IsChild(m.hwnd) &&
        win.web.SendMessageW(WM_FORWARDMSG, 0, (LPARAM)&m)) continue;
    TranslateMessage(&m);
    DispatchMessageW(&m);
  }
  OleUninitialize();
  return 0;
}
