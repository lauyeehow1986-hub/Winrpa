// Integrity levels. Windows (UIPI) lets no process send input, or most window messages, to a
// window of a process at a higher integrity level, and SendInput() gives no error when that
// happens. The R side (R/integrity.R) compares levels before it acts.
#ifndef R_NO_REMAP
#define R_NO_REMAP
#endif
#include <cpp11.hpp>
#include "mta_worker.h"   // utf8_to_wide()
#include "winrpa_core.h"

#include <cstdint>
#include <cstdlib>
#include <string>
#include <vector>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

namespace {

struct Handle {
  HANDLE h = nullptr;
  ~Handle() {
    if (h != nullptr) CloseHandle(h);
  }
};

// The level's RID (0x2000 medium, 0x3000 high, ...), or -1.
int integrity_rid(DWORD pid) {
  Handle proc;
  proc.h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (proc.h == nullptr) return -1;
  Handle token;
  if (!OpenProcessToken(proc.h, TOKEN_QUERY, &token.h)) return -1;
  DWORD need = 0;
  GetTokenInformation(token.h, TokenIntegrityLevel, nullptr, 0, &need);
  if (need == 0) return -1;
  std::vector<unsigned char> buf(need);
  if (!GetTokenInformation(token.h, TokenIntegrityLevel, buf.data(), need, &need)) return -1;
  PSID sid = reinterpret_cast<TOKEN_MANDATORY_LABEL*>(buf.data())->Label.Sid;
  return static_cast<int>(*GetSidSubAuthority(sid, *GetSidSubAuthorityCount(sid) - 1U));
}

struct FindWindowOf {
  DWORD pid;
  HWND hwnd;
};

BOOL CALLBACK first_window_of(HWND hwnd, LPARAM lp) {
  auto* f = reinterpret_cast<FindWindowOf*>(lp);
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid != f->pid || !IsWindowVisible(hwnd)) return TRUE;
  f->hwnd = hwnd;
  return FALSE;
}

// The message is registered under a private name: an app ignores it.
int message_blocked(DWORD pid) {
  static const UINT msg = RegisterWindowMessageW(L"winrpa.integrity.probe");
  FindWindowOf f{pid, nullptr};
  EnumWindows(first_window_of, reinterpret_cast<LPARAM>(&f));
  if (f.hwnd == nullptr || msg == 0U) return NA_INTEGER;
  if (PostMessageW(f.hwnd, msg, 0, 0)) return 0;
  return GetLastError() == ERROR_ACCESS_DENIED ? 1 : NA_INTEGER;
}

}  // namespace
#endif

// `pid` 0 is this R process. NA when Windows does not tell.
[[cpp11::register]]
int cpp_process_integrity(double pid) {
#ifdef _WIN32
  const int rid = integrity_rid(pid == 0 ? GetCurrentProcessId() : static_cast<DWORD>(pid));
  return rid >= 0 ? rid : NA_INTEGER;
#else
  (void)pid;
  winrpa::require_windows_or_stop("cpp_process_integrity()");
  return NA_INTEGER;
#endif
}

// Whether Windows refuses a posted message to the process's window: 1, 0, or NA when it has no
// visible window to ask.
[[cpp11::register]]
int cpp_message_blocked(double pid) {
#ifdef _WIN32
  return message_blocked(static_cast<DWORD>(pid));
#else
  (void)pid;
  winrpa::require_windows_or_stop("cpp_message_blocked()");
  return NA_INTEGER;
#endif
}

[[cpp11::register]]
int cpp_hwnd_pid(std::string hwnd_hex) {
#ifdef _WIN32
  const unsigned long long raw = std::strtoull(hwnd_hex.c_str(), nullptr, 16);
  DWORD pid = 0;
  GetWindowThreadProcessId(reinterpret_cast<HWND>(static_cast<std::uintptr_t>(raw)), &pid);
  return static_cast<int>(pid);
#else
  (void)hwnd_hex;
  winrpa::require_windows_or_stop("cpp_hwnd_pid()");
  return 0;
#endif
}

// The process whose window gets the keystrokes; 0 when no window is in front.
[[cpp11::register]]
int cpp_foreground_pid() {
#ifdef _WIN32
  DWORD pid = 0;
  HWND fg = GetForegroundWindow();
  if (fg != nullptr) GetWindowThreadProcessId(fg, &pid);
  return static_cast<int>(pid);
#else
  winrpa::require_windows_or_stop("cpp_foreground_pid()");
  return 0;
#endif
}

// Whether Windows refuses to start `path` from this process because its manifest asks for more
// rights (ERROR_ELEVATION_REQUIRED). CreateProcess never shows a UAC prompt. Were the program to
// start after all, it is created suspended and ended before any of its code runs.
[[cpp11::register]]
bool cpp_needs_elevation(std::string path) {
#ifdef _WIN32
  const std::wstring exe = winrpa::utf8_to_wide(path);
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  if (CreateProcessW(exe.c_str(), nullptr, nullptr, nullptr, FALSE,
                     CREATE_SUSPENDED | CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    TerminateProcess(pi.hProcess, 0U);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return false;
  }
  return GetLastError() == ERROR_ELEVATION_REQUIRED;
#else
  (void)path;
  winrpa::require_windows_or_stop("cpp_needs_elevation()");
  return false;
#endif
}
