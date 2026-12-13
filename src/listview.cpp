// Win32 ListView (SysListView32) access by window messages, for rpa_listview_*().
//
// LVM_GETITEMTEXT and friends take a pointer to an LVITEM, and the pointer has to be valid in the
// process that owns the list. So each request is written into memory allocated in that process
// (VirtualAllocEx), sent, and read back. Two things vary with the target, not with R:
//   - structure layout: a 32-bit app expects 32-bit LVITEMs even when R is 64-bit;
//   - coordinates: a DPI-unaware app answers in its own unscaled pixels.

#include <cpp11.hpp>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

#include "winrpa_core.h"

#ifdef _WIN32
#include <windows.h>
#include <commctrl.h>

namespace {

constexpr UINT kTimeoutMs = 10000U;

std::wstring lv_to_wide(const std::string& s) {
  if (s.empty()) {
    return std::wstring();
  }
  const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring w(static_cast<size_t>(n > 0 ? n : 0), L'\0');
  if (n > 0) {
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &w[0], n);
  }
  return w;
}

std::string lv_to_utf8(const std::wstring& w) {
  if (w.empty()) {
    return std::string();
  }
  const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0,
                                    nullptr, nullptr);
  std::string out(static_cast<size_t>(n > 0 ? n : 0), '\0');
  if (n > 0) {
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), &out[0], n, nullptr,
                        nullptr);
  }
  return out;
}

// One open list: its process, and a block of that process's memory laid out as
// [0, 256) structure, [256, end) text.
class ListTarget {
 public:
  explicit ListTarget(const std::string& hwnd_hex) {
    unsigned long long raw = 0ULL;
    try {
      raw = std::stoull(hwnd_hex, nullptr, 16);
    } catch (...) {
      cpp11::stop("Invalid hexadecimal HWND string: '%s'.", hwnd_hex.c_str());
    }
    hwnd_ = reinterpret_cast<HWND>(static_cast<std::uintptr_t>(raw));
    if (!IsWindow(hwnd_)) {
      cpp11::stop("Target HWND %s is no longer a valid window.", hwnd_hex.c_str());
    }
    wchar_t cls[256] = {0};
    GetClassNameW(hwnd_, cls, 256);
    std::wstring low(cls);
    for (wchar_t& c : low) {
      c = static_cast<wchar_t>(towlower(c));
    }
    // The LVM_* numbers mean something else to any other control, so never send them blind.
    if (low.find(L"listview") == std::wstring::npos) {
      cpp11::stop("The target is a '%s' window, not a Win32 ListView (SysListView32).",
                  lv_to_utf8(cls).c_str());
    }
    GetWindowThreadProcessId(hwnd_, &pid_);
  }

  ~ListTarget() { close(); }
  ListTarget(const ListTarget&) = delete;
  ListTarget& operator=(const ListTarget&) = delete;

  HWND hwnd() const { return hwnd_; }
  DWORD pid() const { return pid_; }

  LRESULT send(HWND to, UINT msg, WPARAM wp, LPARAM lp) {
    DWORD_PTR res = 0;
    SetLastError(0);
    if (!SendMessageTimeoutW(to, msg, wp, lp, SMTO_ABORTIFHUNG | SMTO_ERRORONEXIT, kTimeoutMs,
                             &res)) {
      const DWORD err = GetLastError();
      if (err == ERROR_ACCESS_DENIED) {
        stop_elevated();
      }
      // The app may still be about to write into the block, so it is leaked, not freed.
      mem_ = nullptr;
      if (!IsWindow(to)) {
        cpp11::stop("The list's window closed while it was being read.");
      }
      cpp11::stop("The list's app (pid %lu) did not answer within %u s.", pid_, kTimeoutMs / 1000U);
    }
    return static_cast<LRESULT>(res);
  }
  LRESULT send(UINT msg, WPARAM wp = 0, LPARAM lp = 0) { return send(hwnd_, msg, wp, lp); }

  int rows() { return static_cast<int>(send(LVM_GETITEMCOUNT)); }

  bool is32() {
    open();
    return is32_;
  }

  // Structures are built byte by byte for the target's pointer size.
  struct Block {
    unsigned char b[256] = {0};
    void i32(size_t at, std::int32_t v) { std::memcpy(b + at, &v, 4); }
    void ptr(size_t at, std::uintptr_t v, bool is32) {
      if (is32) {
        const std::uint32_t p = static_cast<std::uint32_t>(v);
        std::memcpy(b + at, &p, 4);
      } else {
        const std::uint64_t p = static_cast<std::uint64_t>(v);
        std::memcpy(b + at, &p, 8);
      }
    }
  };

  std::uintptr_t text_addr() const { return reinterpret_cast<std::uintptr_t>(mem_) + sizeof(Block); }
  LPARAM block_addr() const { return reinterpret_cast<LPARAM>(mem_); }

  void put(const Block& blk) { write(0, blk.b, sizeof(blk.b)); }
  void get(void* out, size_t n) { read(0, out, n); }

  std::wstring cell(int row, int col) {
    open();
    for (;;) {
      Block it;  // LVITEMW
      it.i32(0, LVIF_TEXT);
      it.i32(4, row);
      it.i32(8, col);
      it.ptr(is32_ ? 20 : 24, text_addr(), is32_);
      it.i32(is32_ ? 24 : 32, static_cast<std::int32_t>(chars_));
      put(it);
      const LRESULT n = send(LVM_GETITEMTEXTW, static_cast<WPARAM>(row), block_addr());
      if (n <= 0) {
        return std::wstring();
      }
      if (static_cast<size_t>(n) >= chars_ - 1 && chars_ < 65536U) {
        reopen(chars_ * 8);  // filled the buffer: there may be more
        continue;
      }
      return text(static_cast<size_t>(n));
    }
  }

  std::vector<std::wstring> headers() {
    std::vector<std::wstring> out;
    const HWND hdr = reinterpret_cast<HWND>(send(LVM_GETHEADER));
    if (!hdr) {
      return out;
    }
    open();
    const int n = static_cast<int>(send(hdr, HDM_GETITEMCOUNT, 0, 0));
    for (int i = 0; i < n; ++i) {
      Block it;  // HDITEMW
      it.i32(0, HDI_TEXT);
      it.ptr(8, text_addr(), is32_);
      it.i32(is32_ ? 16 : 24, static_cast<std::int32_t>(chars_));
      put(it);
      const wchar_t nul = L'\0';
      write(sizeof(Block), &nul, sizeof(nul));
      const bool ok = send(hdr, HDM_GETITEMW, static_cast<WPARAM>(i), block_addr()) != 0;
      std::wstring t = ok ? text(chars_ - 1) : std::wstring();
      out.push_back(t.substr(0, t.find(L'\0')));
    }
    return out;
  }

  // LVM_FINDITEM on the first column: one message when the list keeps its own text, and for an
  // owner-data list one LVN_ODFINDITEM, which the app may or may not answer.
  int find_item(const std::wstring& what, int start) {
    open();
    if (what.empty() || what.size() >= chars_) {
      return -1;
    }
    Block f;  // LVFINDINFOW
    f.i32(0, LVFI_STRING);
    f.ptr(is32_ ? 4 : 8, text_addr(), is32_);
    put(f);
    write(sizeof(Block), what.c_str(), (what.size() + 1) * sizeof(wchar_t));
    return static_cast<int>(send(LVM_FINDITEMW, static_cast<WPARAM>(start - 1), block_addr()));
  }

  void set_state(int row, UINT state, UINT mask) {
    open();
    Block it;
    it.i32(0, LVIF_STATE);
    it.i32(12, static_cast<std::int32_t>(state));
    it.i32(16, static_cast<std::int32_t>(mask));
    put(it);
    send(LVM_SETITEMSTATE, static_cast<WPARAM>(row), block_addr());
  }

  // Cell (or whole-row) rectangle in physical screen pixels.
  bool rect(int row, int col, RECT* out) {
    open();
    RECT r{};
    LRESULT ok = 0;
    if (col <= 0) {
      r.left = col < 0 ? LVIR_BOUNDS : LVIR_LABEL;
      write(0, &r, sizeof(r));
      ok = send(LVM_GETITEMRECT, static_cast<WPARAM>(row), block_addr());
    } else {
      r.left = LVIR_BOUNDS;
      r.top = col;
      write(0, &r, sizeof(r));
      ok = send(LVM_GETSUBITEMRECT, static_cast<WPARAM>(row), block_addr());
    }
    if (!ok) {
      return false;
    }
    get(&r, sizeof(r));
    // The answer is in the app's own client pixels. Put it on the app's screen, then map the
    // app's view of its window onto the real one: the two differ when Windows scales the app.
    RECT seen{}, real{}, client{};
    POINT org{0, 0};
    const DPI_AWARENESS_CONTEXT old =
        SetThreadDpiAwarenessContext(GetWindowDpiAwarenessContext(hwnd_));
    GetWindowRect(hwnd_, &seen);
    GetClientRect(hwnd_, &client);
    ClientToScreen(hwnd_, &org);
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    GetWindowRect(hwnd_, &real);
    if (old) {
      SetThreadDpiAwarenessContext(old);
    }
    const double sx = seen.right > seen.left
                          ? static_cast<double>(real.right - real.left) / (seen.right - seen.left)
                          : 1.0;
    const double sy = seen.bottom > seen.top
                          ? static_cast<double>(real.bottom - real.top) / (seen.bottom - seen.top)
                          : 1.0;
    // Keep to what is on show: a wide row runs on past the window's edge.
    r.left = (std::max)(r.left, client.left);
    r.top = (std::max)(r.top, client.top);
    r.right = (std::min)(r.right, client.right);
    r.bottom = (std::min)(r.bottom, client.bottom);
    out->left = static_cast<LONG>(real.left + (org.x + r.left - seen.left) * sx + 0.5);
    out->top = static_cast<LONG>(real.top + (org.y + r.top - seen.top) * sy + 0.5);
    out->right = static_cast<LONG>(real.left + (org.x + r.right - seen.left) * sx + 0.5);
    out->bottom = static_cast<LONG>(real.top + (org.y + r.bottom - seen.top) * sy + 0.5);
    return r.right > r.left && r.bottom > r.top;
  }

 private:
  [[noreturn]] void stop_elevated() {
    cpp11::stop(
        "Windows refused access to the list's app (pid %lu): it runs as administrator or in "
        "another account. Run R with the same rights.",
        pid_);
  }

  void open() {
    if (mem_) {
      return;
    }
    if (!proc_) {
      proc_ = OpenProcess(PROCESS_VM_OPERATION | PROCESS_VM_READ | PROCESS_VM_WRITE |
                              PROCESS_QUERY_LIMITED_INFORMATION,
                          FALSE, pid_);
      if (!proc_) {
        if (GetLastError() == ERROR_ACCESS_DENIED) {
          stop_elevated();
        }
        cpp11::stop("OpenProcess failed for pid %lu (Win32 error %lu).", pid_, GetLastError());
      }
      BOOL wow = FALSE;
      IsWow64Process(proc_, &wow);
      is32_ = wow != FALSE || sizeof(void*) == 4;
    }
    mem_ = VirtualAllocEx(proc_, nullptr, sizeof(Block) + chars_ * sizeof(wchar_t),
                          MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!mem_) {
      cpp11::stop("VirtualAllocEx failed in pid %lu (Win32 error %lu).", pid_, GetLastError());
    }
  }

  void reopen(size_t chars) {
    if (mem_) {
      VirtualFreeEx(proc_, mem_, 0, MEM_RELEASE);
      mem_ = nullptr;
    }
    chars_ = chars;
    open();
  }

  void close() {
    if (mem_) {
      VirtualFreeEx(proc_, mem_, 0, MEM_RELEASE);
      mem_ = nullptr;
    }
    if (proc_) {
      CloseHandle(proc_);
      proc_ = nullptr;
    }
  }

  void write(size_t at, const void* p, size_t n) {
    if (!WriteProcessMemory(proc_, static_cast<char*>(mem_) + at, p, n, nullptr)) {
      cpp11::stop("WriteProcessMemory failed in pid %lu (Win32 error %lu).", pid_, GetLastError());
    }
  }
  void read(size_t at, void* p, size_t n) {
    if (!ReadProcessMemory(proc_, static_cast<char*>(mem_) + at, p, n, nullptr)) {
      cpp11::stop("ReadProcessMemory failed in pid %lu (Win32 error %lu).", pid_, GetLastError());
    }
  }
  std::wstring text(size_t n) {
    std::wstring w((std::min)(n, chars_), L'\0');
    read(sizeof(Block), &w[0], w.size() * sizeof(wchar_t));
    return w;
  }

  HWND hwnd_ = nullptr;
  DWORD pid_ = 0;
  HANDLE proc_ = nullptr;
  void* mem_ = nullptr;
  size_t chars_ = 512;
  bool is32_ = false;
};

bool lv_matches(const std::wstring& cell, const std::wstring& what, bool partial) {
  return partial ? cell.find(what) != std::wstring::npos : cell == what;
}

}  // namespace
#endif

[[cpp11::register]]
cpp11::list cpp_listview_info(std::string hwnd_hex) {
#ifdef _WIN32
  ListTarget lv(hwnd_hex);
  cpp11::writable::strings cols;
  for (const std::wstring& h : lv.headers()) {
    cols.push_back(cpp11::r_string(lv_to_utf8(h)));
  }
  const LONG_PTR style = GetWindowLongPtrW(lv.hwnd(), GWL_STYLE);
  const int selected = static_cast<int>(
      lv.send(LVM_GETNEXTITEM, static_cast<WPARAM>(-1), MAKELPARAM(LVNI_SELECTED, 0)));
  int view = static_cast<int>(lv.send(LVM_GETVIEW));
  if (view == LV_VIEW_ICON) {
    // Apps without the version 6 common controls do not know that message and answer 0. The style
    // bits use the same numbers (icon 0, report 1, small icon 2, list 3).
    view = static_cast<int>(GetWindowLongW(lv.hwnd(), GWL_STYLE) & LVS_TYPEMASK);
  }
  using namespace cpp11::literals;
  return cpp11::writable::list({
      "rows"_nm = lv.rows(),
      "columns"_nm = cols,
      "view"_nm = view,
      "owner_data"_nm = (style & LVS_OWNERDATA) != 0,
      "selected"_nm = selected,
      "selected_count"_nm = static_cast<int>(lv.send(LVM_GETSELECTEDCOUNT)),
      "top"_nm = static_cast<int>(lv.send(LVM_GETTOPINDEX)),
      "per_page"_nm = static_cast<int>(lv.send(LVM_GETCOUNTPERPAGE)),
      "bits"_nm = lv.is32() ? 32 : 64,
      "pid"_nm = static_cast<int>(lv.pid()),
  });
#else
  (void)hwnd_hex;
  winrpa::require_windows_or_stop("cpp_listview_info()");
  return cpp11::list();
#endif
}

// Cells of `rows` x `cols` (0-based), column by column.
[[cpp11::register]]
cpp11::strings cpp_listview_read(std::string hwnd_hex, cpp11::integers rows, cpp11::integers cols) {
#ifdef _WIN32
  ListTarget lv(hwnd_hex);
  cpp11::writable::strings out;
  out.reserve(rows.size() * cols.size());
  R_xlen_t done = 0;
  for (R_xlen_t c = 0; c < cols.size(); ++c) {
    for (R_xlen_t r = 0; r < rows.size(); ++r) {
      if ((done++ & 255) == 0) {
        winrpa::check_abort_or_interrupt();
      }
      out.push_back(cpp11::r_string(lv_to_utf8(lv.cell(rows[r], cols[c]))));
    }
  }
  return out;
#else
  (void)hwnd_hex;
  (void)rows;
  (void)cols;
  winrpa::require_windows_or_stop("cpp_listview_read()");
  return cpp11::strings();
#endif
}

// First row at or after `start` (0-based) whose cell in `col` matches, or -1.
[[cpp11::register]]
int cpp_listview_find(std::string hwnd_hex, std::string text, int col, int start, bool partial) {
#ifdef _WIN32
  ListTarget lv(hwnd_hex);
  const std::wstring what = lv_to_wide(text);
  if (col == 0 && !partial) {
    // LVM_FINDITEM ignores case and wraps round on some lists, so its answer is only a hint.
    const int hit = lv.find_item(what, start);
    if (hit >= start && lv_matches(lv.cell(hit, 0), what, false) &&
        (hit == start || !lv_matches(lv.cell(start, 0), what, false))) {
      return hit;
    }
  }
  const int n = lv.rows();
  for (int r = start; r < n; ++r) {
    if ((r & 255) == 0) {
      winrpa::check_abort_or_interrupt();
    }
    if (lv_matches(lv.cell(r, col), what, partial)) {
      return r;
    }
  }
  return -1;
#else
  (void)hwnd_hex;
  (void)text;
  (void)col;
  (void)start;
  (void)partial;
  winrpa::require_windows_or_stop("cpp_listview_find()");
  return -1;
#endif
}

// Scrolls `row` into view and makes it the only selected row. TRUE when the list says it took.
[[cpp11::register]]
bool cpp_listview_select(std::string hwnd_hex, int row) {
#ifdef _WIN32
  winrpa::check_abort_or_interrupt();
  ListTarget lv(hwnd_hex);
  lv.send(LVM_ENSUREVISIBLE, static_cast<WPARAM>(row), FALSE);
  const UINT both = LVIS_SELECTED | LVIS_FOCUSED;
  if (lv.send(LVM_GETSELECTEDCOUNT) != 1 ||
      !(lv.send(LVM_GETITEMSTATE, static_cast<WPARAM>(row), LVIS_SELECTED) & LVIS_SELECTED)) {
    lv.set_state(-1, 0, LVIS_SELECTED);
  }
  lv.set_state(row, both, both);
  return (lv.send(LVM_GETITEMSTATE, static_cast<WPARAM>(row), LVIS_SELECTED) & LVIS_SELECTED) != 0;
#else
  (void)hwnd_hex;
  (void)row;
  winrpa::require_windows_or_stop("cpp_listview_select()");
  return false;
#endif
}

// Screen rectangle (left, top, right, bottom) of a cell, or of the row when `col` is -1. Scrolls
// the row into view first when `scroll`. Empty when no part of it is on show.
[[cpp11::register]]
cpp11::integers cpp_listview_rect(std::string hwnd_hex, int row, int col, bool scroll) {
#ifdef _WIN32
  ListTarget lv(hwnd_hex);
  if (scroll) {
    lv.send(LVM_ENSUREVISIBLE, static_cast<WPARAM>(row), FALSE);
  }
  RECT r{};
  cpp11::writable::integers out;
  if (lv.rect(row, col, &r)) {
    out.push_back(static_cast<int>(r.left));
    out.push_back(static_cast<int>(r.top));
    out.push_back(static_cast<int>(r.right));
    out.push_back(static_cast<int>(r.bottom));
  }
  return out;
#else
  (void)hwnd_hex;
  (void)row;
  (void)col;
  (void)scroll;
  winrpa::require_windows_or_stop("cpp_listview_rect()");
  return cpp11::integers();
#endif
}
