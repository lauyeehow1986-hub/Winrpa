// DPI click probe for E1. One source, built three times with different DPI manifests
// (probe.unaware.manifest, probe.system.manifest, probe.pmv2.manifest).
// Five buttons sit near the corners and the centre. Every mouse press is logged, in the
// app's own client coordinates, to the JSON-lines file given by --log, with the window's DPI
// and the button layout, so the robot can work out how far each click landed from its target.
//   dpi-probe-<mode>.exe --log <file> [--x <px> --y <px>]
#include <windows.h>
#include <commctrl.h>
#include <shellscalingapi.h>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <string>

namespace {
const wchar_t* kNames[5] = {L"Alpha", L"Bravo", L"Charlie", L"Delta", L"Echo"};
const int kPos[5][2] = {{20, 20}, {600, 20}, {310, 238}, {20, 456}, {600, 456}};  // 96-DPI px
const int kBtnW = 140, kBtnH = 44, kClientW = 760, kClientH = 520;
HWND g_main = nullptr;
HWND g_btn[5] = {};
HFONT g_font = nullptr;
FILE* g_log = nullptr;
const char* g_mode = "unknown";

UINT dpi_of(HWND h) { return GetDpiForWindow(h); }
int sc(int v, UINT dpi) { return MulDiv(v, static_cast<int>(dpi), 96); }

void logf(const char* fmt, ...) {
  if (!g_log) return;
  va_list ap;
  va_start(ap, fmt);
  std::fprintf(g_log, "{\"t\":%llu,", static_cast<unsigned long long>(GetTickCount64()));
  std::vfprintf(g_log, fmt, ap);
  std::fputs("}\n", g_log);
  std::fflush(g_log);
  va_end(ap);
}

std::string narrow(const wchar_t* w) {
  char buf[64];
  WideCharToMultiByte(CP_UTF8, 0, w, -1, buf, sizeof buf, nullptr, nullptr);
  return buf;
}

void log_layout(const char* why) {
  const UINT dpi = dpi_of(g_main);
  RECT cr;
  GetClientRect(g_main, &cr);
  POINT org{0, 0};
  ClientToScreen(g_main, &org);
  std::string b = "[";
  for (int i = 0; i < 5; ++i) {
    RECT r;
    GetWindowRect(g_btn[i], &r);
    MapWindowPoints(HWND_DESKTOP, g_main, reinterpret_cast<POINT*>(&r), 2);
    char one[160];
    std::snprintf(one, sizeof one, "%s{\"name\":\"%s\",\"l\":%ld,\"t\":%ld,\"r\":%ld,\"b\":%ld}",
                  i ? "," : "", narrow(kNames[i]).c_str(), r.left, r.top, r.right, r.bottom);
    b += one;
  }
  b += "]";
  logf("\"event\":\"layout\",\"why\":\"%s\",\"mode\":\"%s\",\"dpi\":%u,\"client_w\":%ld,\"client_h\":%ld,"
       "\"origin_x\":%ld,\"origin_y\":%ld,\"buttons\":%s",
       why, g_mode, dpi, cr.right, cr.bottom, org.x, org.y, b.c_str());
}

void relayout() {
  const UINT dpi = dpi_of(g_main);
  if (g_font) DeleteObject(g_font);
  g_font = CreateFontW(-sc(15, dpi), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                       CLEARTYPE_QUALITY, 0, L"Segoe UI");
  for (int i = 0; i < 5; ++i) {
    SetWindowPos(g_btn[i], nullptr, sc(kPos[i][0], dpi), sc(kPos[i][1], dpi), sc(kBtnW, dpi),
                 sc(kBtnH, dpi), SWP_NOZORDER | SWP_NOACTIVATE);
    SendMessageW(g_btn[i], WM_SETFONT, reinterpret_cast<WPARAM>(g_font), TRUE);
  }
}

LRESULT CALLBACK btn_proc(HWND h, UINT m, WPARAM wp, LPARAM lp, UINT_PTR id, DWORD_PTR) {
  if (m == WM_LBUTTONDOWN) {
    POINT p{static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp))};
    MapWindowPoints(h, g_main, &p, 1);
    logf("\"event\":\"down\",\"on\":\"%s\",\"x\":%ld,\"y\":%ld,\"dpi\":%u", narrow(kNames[id]).c_str(),
         p.x, p.y, dpi_of(g_main));
  }
  return DefSubclassProc(h, m, wp, lp);
}

LRESULT CALLBACK wnd_proc(HWND h, UINT m, WPARAM wp, LPARAM lp) {
  switch (m) {
    case WM_LBUTTONDOWN:
      logf("\"event\":\"down\",\"on\":\"none\",\"x\":%d,\"y\":%d,\"dpi\":%u",
           static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp)), dpi_of(h));
      return 0;
    case WM_COMMAND:
      if (HIWORD(wp) == BN_CLICKED && LOWORD(wp) >= 101 && LOWORD(wp) <= 105)
        logf("\"event\":\"clicked\",\"on\":\"%s\"", narrow(kNames[LOWORD(wp) - 101]).c_str());
      return 0;
    case WM_DPICHANGED: {
      const RECT* r = reinterpret_cast<const RECT*>(lp);
      SetWindowPos(h, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top,
                   SWP_NOZORDER | SWP_NOACTIVATE);
      relayout();
      log_layout("dpichanged");
      return 0;
    }
    case WM_DISPLAYCHANGE:
    case WM_SETTINGCHANGE:
      log_layout("settingchange");
      break;
    case WM_DESTROY:
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(h, m, wp, lp);
}
}  // namespace

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, PWSTR, int show) {
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  std::wstring log_path;
  int x = 100, y = 100;
  for (int i = 1; i + 1 < argc; ++i) {
    if (!wcscmp(argv[i], L"--log")) log_path = argv[++i];
    else if (!wcscmp(argv[i], L"--x")) x = _wtoi(argv[++i]);
    else if (!wcscmp(argv[i], L"--y")) y = _wtoi(argv[++i]);
  }
  switch (GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext())) {
    case DPI_AWARENESS_UNAWARE: g_mode = "unaware"; break;
    case DPI_AWARENESS_SYSTEM_AWARE: g_mode = "system"; break;
    case DPI_AWARENESS_PER_MONITOR_AWARE: g_mode = "per_monitor"; break;
    default: break;
  }
  if (!log_path.empty()) g_log = _wfopen(log_path.c_str(), L"a");
  INITCOMMONCONTROLSEX icc{sizeof icc, ICC_STANDARD_CLASSES};
  InitCommonControlsEx(&icc);
  WNDCLASSW wc{};
  wc.lpfnWndProc = wnd_proc;
  wc.hInstance = inst;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
  wc.lpszClassName = L"CardioSysDpiProbe";
  RegisterClassW(&wc);
  std::wstring title = L"DPI probe ";
  title += std::wstring(g_mode, g_mode + std::strlen(g_mode));
  // Size the frame for the DPI of the monitor the window will open on.
  const UINT dpi0 = GetDpiForSystem();
  RECT want{0, 0, sc(kClientW, dpi0), sc(kClientH, dpi0)};
  AdjustWindowRectExForDpi(&want, WS_OVERLAPPEDWINDOW, FALSE, 0, dpi0);
  g_main = CreateWindowExW(0, wc.lpszClassName, title.c_str(), WS_OVERLAPPEDWINDOW, x, y,
                           want.right - want.left, want.bottom - want.top, nullptr, nullptr, inst, nullptr);
  for (int i = 0; i < 5; ++i) {
    g_btn[i] = CreateWindowExW(0, L"BUTTON", kNames[i], WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 0, 0, 10, 10,
                               g_main, reinterpret_cast<HMENU>(static_cast<INT_PTR>(101 + i)), inst, nullptr);
    SetWindowSubclass(g_btn[i], btn_proc, static_cast<UINT_PTR>(i), 0);
  }
  // A per-monitor window may open on a monitor whose DPI differs from the system DPI.
  const UINT dpi = dpi_of(g_main);
  if (dpi != dpi0) {
    RECT r{0, 0, sc(kClientW, dpi), sc(kClientH, dpi)};
    AdjustWindowRectExForDpi(&r, WS_OVERLAPPEDWINDOW, FALSE, 0, dpi);
    SetWindowPos(g_main, nullptr, 0, 0, r.right - r.left, r.bottom - r.top, SWP_NOMOVE | SWP_NOZORDER);
  }
  relayout();
  ShowWindow(g_main, show);
  UpdateWindow(g_main);
  log_layout("start");
  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }
  if (g_log) std::fclose(g_log);
  return 0;
}
