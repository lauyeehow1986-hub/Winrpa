// Java Access Bridge (JAB) client.
//
// Swing and AWT draw their own controls, so UI Automation sees a Java window as one pane. When
// the Access Bridge is enabled (jabswitch -enable, or assistive_technologies in
// ~/.accessibility.properties), the JVM serves its accessibility tree to clients of
// WindowsAccessBridge-64.dll. This file is such a client.
//
// - The DLL is loaded at run time (LoadLibrary), never linked, so winrpa builds and loads on PCs
//   without Java. Struct layouts and signatures follow the 64-bit bridge ABI (JOBJECT64 = jlong,
//   vmID = long), declared here rather than taken from the JDK headers.
// - The bridge talks to each JVM through window messages to a hidden window that Windows_run()
//   creates on the calling thread, so that thread must pump messages for as long as the bridge
//   is used. All bridge calls therefore run on one dedicated thread that does nothing else; R
//   posts work to it and waits with a timeout.
// - A bridge call that makes Java open a modal dialog (an action on a button whose handler calls
//   JOptionPane) does not return until the dialog is closed: the JVM runs the action with
//   invokeAndWait. The R side times out instead of hanging, and the JAB thread stays busy until
//   the dialog goes away. Clicking such buttons with the mouse avoids it.

#include <cpp11.hpp>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <chrono>
#include <cwchar>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <future>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <vector>

namespace {

// ---- the 64-bit bridge ABI -------------------------------------------------------------------
typedef std::int64_t JOBJECT64;
typedef std::int32_t jint;
const int kMaxString = 1024;
const int kShortString = 256;

struct AccessibleContextInfo {
  wchar_t name[kMaxString];
  wchar_t description[kMaxString];
  wchar_t role[kShortString];
  wchar_t role_en_US[kShortString];
  wchar_t states[kShortString];
  wchar_t states_en_US[kShortString];
  jint indexInParent;
  jint childrenCount;
  jint x;
  jint y;
  jint width;
  jint height;
  BOOL accessibleComponent;
  BOOL accessibleAction;
  BOOL accessibleSelection;
  BOOL accessibleText;
  BOOL accessibleInterfaces;
};

struct AccessibleTextInfo {
  jint charCount;
  jint caretIndex;
  jint indexAtPoint;
};

struct AccessibleActionInfo {
  wchar_t name[kShortString];
};
struct AccessibleActions {
  jint actionsCount;
  AccessibleActionInfo actionInfo[256];
};
struct AccessibleActionsToDo {
  jint actionsCount;
  AccessibleActionInfo actions[32];
};

struct AccessibleTableInfo {
  JOBJECT64 caption;
  JOBJECT64 summary;
  jint rowCount;
  jint columnCount;
  JOBJECT64 accessibleContext;
  JOBJECT64 accessibleTable;
};
struct AccessibleTableCellInfo {
  JOBJECT64 accessibleContext;
  jint index;
  jint row;
  jint column;
  jint rowExtent;
  jint columnExtent;
  unsigned char isSelected;
};

struct AccessBridgeVersionInfo {
  wchar_t VMversion[kShortString];
  wchar_t bridgeJavaClassVersion[kShortString];
  wchar_t bridgeJavaDLLVersion[kShortString];
  wchar_t bridgeWinDLLVersion[kShortString];
};

struct Api {
  void (*Windows_run)() = nullptr;
  BOOL (*isJavaWindow)(HWND) = nullptr;
  BOOL (*getAccessibleContextFromHWND)(HWND, long*, JOBJECT64*) = nullptr;
  HWND (*getHWNDFromAccessibleContext)(long, JOBJECT64) = nullptr;
  BOOL (*getAccessibleContextInfo)(long, JOBJECT64, AccessibleContextInfo*) = nullptr;
  JOBJECT64 (*getAccessibleChildFromContext)(long, JOBJECT64, jint) = nullptr;
  JOBJECT64 (*getAccessibleParentFromContext)(long, JOBJECT64) = nullptr;
  void (*releaseJavaObject)(long, JOBJECT64) = nullptr;
  BOOL (*getVersionInfo)(long, AccessBridgeVersionInfo*) = nullptr;
  BOOL (*getAccessibleActions)(long, JOBJECT64, AccessibleActions*) = nullptr;
  BOOL (*doAccessibleActions)(long, JOBJECT64, AccessibleActionsToDo*, jint*) = nullptr;
  BOOL (*setTextContents)(long, JOBJECT64, const wchar_t*) = nullptr;
  BOOL (*getAccessibleTextInfo)(long, JOBJECT64, AccessibleTextInfo*, jint, jint) = nullptr;
  BOOL (*getAccessibleTextRange)(long, JOBJECT64, jint, jint, wchar_t*, short) = nullptr;
  BOOL (*requestFocus)(long, JOBJECT64) = nullptr;
  BOOL (*getVirtualAccessibleName)(long, JOBJECT64, wchar_t*, int) = nullptr;
  void (*addAccessibleSelectionFromContext)(long, JOBJECT64, int) = nullptr;
  void (*clearAccessibleSelectionFromContext)(long, JOBJECT64) = nullptr;
  BOOL (*getAccessibleTableInfo)(long, JOBJECT64, AccessibleTableInfo*) = nullptr;
  BOOL (*getAccessibleTableCellInfo)(long, JOBJECT64, jint, jint, AccessibleTableCellInfo*) = nullptr;
  BOOL (*getAccessibleContextWithFocus)(HWND, long*, JOBJECT64*) = nullptr;
};

std::string to_utf8(const wchar_t* w) {
  if (w == nullptr || *w == L'\0') return {};
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return {};
  std::string out(static_cast<size_t>(n - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w, -1, &out[0], n, nullptr, nullptr);
  return out;
}

std::wstring to_wide(const std::string& s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(static_cast<size_t>(n), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &out[0], n);
  return out;
}

// ---- the JAB thread -------------------------------------------------------------------------
class JabThread {
 public:
  static JabThread& get() {
    static JabThread* t = new JabThread();  // never destroyed: the thread lives with the process
    return *t;
  }

  // Load the DLL and start the bridge (once). Returns "" or an error message.
  std::string start(const std::string& dll) {
    std::unique_lock<std::mutex> lk(m_);
    if (state_ == kReady) return {};
    if (state_ == kFailed) state_ = kNone;  // a failed load may be retried with another path
    if (state_ == kNone) {
      dll_ = dll;
      state_ = kStarting;
      std::thread(&JabThread::run, this).detach();
    }
    cv_.wait(lk, [this] { return state_ != kStarting; });
    return state_ == kReady ? std::string() : error_;
  }

  bool ready() {
    std::lock_guard<std::mutex> lk(m_);
    return state_ == kReady;
  }
  std::string dll_path() {
    std::lock_guard<std::mutex> lk(m_);
    return loaded_path_;
  }

  // Run f on the JAB thread and wait up to timeout_s. Throws on timeout.
  template <typename T>
  T call(std::function<T()> f, double timeout_s) {
    if (!ready()) throw std::runtime_error("The Java Access Bridge is not started; call rpa_jab_start() first.");
    auto task = std::make_shared<std::packaged_task<T()>>(std::move(f));
    std::future<T> fut = task->get_future();
    post([task] { (*task)(); });
    if (fut.wait_for(std::chrono::duration<double>(timeout_s)) != std::future_status::ready) {
      throw std::runtime_error(
          "The Java Access Bridge call did not return in time. A modal dialog opened by a Java "
          "action keeps the bridge busy until it is closed; click such buttons with the mouse.");
    }
    return fut.get();
  }

  // Fire and forget (object releases from R finalizers).
  void post(std::function<void()> f) {
    {
      std::lock_guard<std::mutex> lk(qm_);
      q_.push(std::move(f));
    }
    SetEvent(wake_);
  }

  Api api;

 private:
  enum State { kNone, kStarting, kReady, kFailed };

  JabThread() : wake_(CreateEventW(nullptr, FALSE, FALSE, nullptr)) {}

  template <typename F>
  bool load(HMODULE h, const char* name, F& fp) {
    fp = reinterpret_cast<F>(reinterpret_cast<void*>(GetProcAddress(h, name)));
    return fp != nullptr;
  }

  void pump_for(DWORD ms) {
    const ULONGLONG end = GetTickCount64() + ms;
    MSG msg;
    while (GetTickCount64() < end) {
      while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
      }
      MsgWaitForMultipleObjects(0, nullptr, FALSE, 20, QS_ALLINPUT);
    }
  }

  void run() {
    MSG msg;
    PeekMessageW(&msg, nullptr, 0, 0, PM_NOREMOVE);  // create this thread's message queue
    std::wstring wpath = to_wide(dll_);
    HMODULE h = LoadLibraryW(wpath.c_str());
    std::string err;
    if (h == nullptr) {
      err = "Could not load " + dll_ + " (error " + std::to_string(GetLastError()) +
            "). It ships in a 64-bit JDK/JRE's bin folder.";
    } else {
      Api& a = api;
      bool ok = load(h, "Windows_run", a.Windows_run) && load(h, "isJavaWindow", a.isJavaWindow) &&
                load(h, "getAccessibleContextFromHWND", a.getAccessibleContextFromHWND) &&
                load(h, "getHWNDFromAccessibleContext", a.getHWNDFromAccessibleContext) &&
                load(h, "getAccessibleContextInfo", a.getAccessibleContextInfo) &&
                load(h, "getAccessibleChildFromContext", a.getAccessibleChildFromContext) &&
                load(h, "getAccessibleParentFromContext", a.getAccessibleParentFromContext) &&
                load(h, "releaseJavaObject", a.releaseJavaObject) &&
                load(h, "getVersionInfo", a.getVersionInfo) &&
                load(h, "getAccessibleActions", a.getAccessibleActions) &&
                load(h, "doAccessibleActions", a.doAccessibleActions) &&
                load(h, "setTextContents", a.setTextContents) &&
                load(h, "getAccessibleTextInfo", a.getAccessibleTextInfo) &&
                load(h, "getAccessibleTextRange", a.getAccessibleTextRange) &&
                load(h, "requestFocus", a.requestFocus) &&
                load(h, "getVirtualAccessibleName", a.getVirtualAccessibleName) &&
                load(h, "addAccessibleSelectionFromContext", a.addAccessibleSelectionFromContext) &&
                load(h, "clearAccessibleSelectionFromContext", a.clearAccessibleSelectionFromContext) &&
                load(h, "getAccessibleTableInfo", a.getAccessibleTableInfo) &&
                load(h, "getAccessibleTableCellInfo", a.getAccessibleTableCellInfo) &&
                load(h, "getAccessibleContextWithFocus", a.getAccessibleContextWithFocus);
      if (!ok) {
        err = dll_ + " is not a Java Access Bridge client DLL (missing exports).";
      } else {
        api.Windows_run();
        pump_for(400);  // let running JVMs answer the bridge's hello
        wchar_t buf[MAX_PATH];
        GetModuleFileNameW(h, buf, MAX_PATH);
        std::lock_guard<std::mutex> lk(m_);
        loaded_path_ = to_utf8(buf);
      }
    }
    {
      std::lock_guard<std::mutex> lk(m_);
      state_ = err.empty() ? kReady : kFailed;
      error_ = err;
    }
    cv_.notify_all();
    if (!err.empty()) return;

    for (;;) {
      MsgWaitForMultipleObjects(1, &wake_, FALSE, INFINITE, QS_ALLINPUT);
      while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
      }
      for (;;) {
        std::function<void()> f;
        {
          std::lock_guard<std::mutex> lk(qm_);
          if (q_.empty()) break;
          f = std::move(q_.front());
          q_.pop();
        }
        try {
          f();
        } catch (...) {
        }
      }
    }
  }

  std::mutex m_;
  std::condition_variable cv_;
  State state_ = kNone;
  std::string dll_, error_, loaded_path_;

  std::mutex qm_;
  std::queue<std::function<void()>> q_;
  HANDLE wake_;
};

// One Java object reference. Released on the JAB thread when R collects it.
struct JabRef {
  long vm;
  JOBJECT64 ac;
  JabRef(long v, JOBJECT64 a) : vm(v), ac(a) {}
  ~JabRef() {
    JabThread& t = JabThread::get();
    if (ac != 0 && t.ready()) {
      long v = vm;
      JOBJECT64 a = ac;
      t.post([v, a] { JabThread::get().api.releaseJavaObject(v, a); });
    }
  }
};

typedef cpp11::external_pointer<JabRef> jab_ptr;

JabRef* deref(SEXP p) {
  jab_ptr ptr(p);
  if (ptr.get() == nullptr) cpp11::stop("This Java element is no longer valid.");
  return ptr.get();
}

cpp11::sexp wrap(long vm, JOBJECT64 ac) {
  if (ac == 0) return R_NilValue;
  return cpp11::sexp(static_cast<SEXP>(jab_ptr(new JabRef(vm, ac))));
}

struct Info {
  bool ok = false;
  std::string name, description, role, states, virtual_name;
  int index = -1, children = 0, x = 0, y = 0, w = 0, h = 0;
  bool has_action = false, has_selection = false, has_text = false;
};

Info read_info(long vm, JOBJECT64 ac, bool virtual_name) {
  Api& a = JabThread::get().api;
  Info r;
  auto ci = std::make_unique<AccessibleContextInfo>();
  if (!a.getAccessibleContextInfo(vm, ac, ci.get())) return r;
  r.ok = true;
  r.name = to_utf8(ci->name);
  r.description = to_utf8(ci->description);
  r.role = to_utf8(ci->role_en_US);
  r.states = to_utf8(ci->states_en_US);
  r.index = ci->indexInParent;
  r.children = ci->childrenCount;
  r.x = ci->x;
  r.y = ci->y;
  r.w = ci->width;
  r.h = ci->height;
  r.has_action = ci->accessibleAction != 0;
  r.has_selection = ci->accessibleSelection != 0;
  r.has_text = ci->accessibleText != 0;
  if (virtual_name) {
    wchar_t buf[kMaxString] = {0};
    if (a.getVirtualAccessibleName(vm, ac, buf, kMaxString)) r.virtual_name = to_utf8(buf);
  }
  return r;
}

std::string read_text(long vm, JOBJECT64 ac) {
  Api& a = JabThread::get().api;
  AccessibleTextInfo ti{};
  if (!a.getAccessibleTextInfo(vm, ac, &ti, 0, 0) || ti.charCount <= 0) return {};
  std::wstring out;
  const jint chunk = 1000;
  for (jint s = 0; s < ti.charCount; s += chunk) {
    jint e = std::min<jint>(ti.charCount, s + chunk) - 1;
    std::vector<wchar_t> buf(static_cast<size_t>(chunk + 2), L'\0');
    if (!a.getAccessibleTextRange(vm, ac, s, e, buf.data(), static_cast<short>(chunk + 1))) break;
    out.append(buf.data());
  }
  return to_utf8(out.c_str());
}

}  // namespace

static cpp11::list impl_jab_start(std::string dll, double timeout) {
  using namespace cpp11::literals;
  std::string err = JabThread::get().start(dll);
  if (!err.empty()) return cpp11::writable::list({"ok"_nm = false, "dll"_nm = dll, "error"_nm = err});
  return cpp11::writable::list({"ok"_nm = true, "dll"_nm = JabThread::get().dll_path(), "error"_nm = ""});
}

static bool impl_jab_started() { return JabThread::get().ready(); }

static bool impl_jab_is_java_window(double hwnd, double timeout) {
  HWND h = reinterpret_cast<HWND>(static_cast<std::intptr_t>(hwnd));
  return JabThread::get().call<bool>([h] { return JabThread::get().api.isJavaWindow(h) != 0; }, timeout);
}

static cpp11::sexp impl_jab_from_hwnd(double hwnd, double timeout) {
  HWND h = reinterpret_cast<HWND>(static_cast<std::intptr_t>(hwnd));
  struct R { long vm = 0; JOBJECT64 ac = 0; };
  R r = JabThread::get().call<R>([h] {
    R out;
    if (!JabThread::get().api.getAccessibleContextFromHWND(h, &out.vm, &out.ac)) out.ac = 0;
    return out;
  }, timeout);
  return wrap(r.vm, r.ac);
}

static cpp11::sexp impl_jab_focused(double hwnd, double timeout) {
  HWND h = reinterpret_cast<HWND>(static_cast<std::intptr_t>(hwnd));
  struct R { long vm = 0; JOBJECT64 ac = 0; };
  R r = JabThread::get().call<R>([h] {
    R out;
    if (!JabThread::get().api.getAccessibleContextWithFocus(h, &out.vm, &out.ac)) out.ac = 0;
    return out;
  }, timeout);
  return wrap(r.vm, r.ac);
}

static cpp11::list impl_jab_info(SEXP el, double timeout) {
  using namespace cpp11::literals;
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  struct R { Info i; std::string text, actions; double hwnd = 0; };
  R r = JabThread::get().call<R>([vm, ac] {
    R out;
    out.i = read_info(vm, ac, true);
    if (out.i.ok && out.i.has_text) out.text = read_text(vm, ac);
    if (out.i.ok && out.i.has_action) {
      auto acts = std::make_unique<AccessibleActions>();
      if (JabThread::get().api.getAccessibleActions(vm, ac, acts.get())) {
        for (jint k = 0; k < acts->actionsCount && k < 256; ++k) {
          if (k) out.actions += ";";
          out.actions += to_utf8(acts->actionInfo[k].name);
        }
      }
    }
    out.hwnd = static_cast<double>(reinterpret_cast<std::intptr_t>(
        JabThread::get().api.getHWNDFromAccessibleContext(vm, ac)));
    return out;
  }, timeout);
  if (!r.i.ok) cpp11::stop("The Java element is gone (getAccessibleContextInfo failed).");
  return cpp11::writable::list({
      "name"_nm = r.i.name, "virtual_name"_nm = r.i.virtual_name, "description"_nm = r.i.description,
      "role"_nm = r.i.role, "states"_nm = r.i.states, "index_in_parent"_nm = r.i.index,
      "children"_nm = r.i.children, "left"_nm = r.i.x, "top"_nm = r.i.y,
      "right"_nm = r.i.x + r.i.w, "bottom"_nm = r.i.y + r.i.h, "text"_nm = r.text,
      "actions"_nm = r.actions, "selection"_nm = r.i.has_selection, "hwnd"_nm = r.hwnd,
      "vm_id"_nm = static_cast<double>(vm)});
}

static cpp11::sexp impl_jab_child(SEXP el, int index, double timeout) {
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  JOBJECT64 c = JabThread::get().call<JOBJECT64>(
      [vm, ac, index] { return JabThread::get().api.getAccessibleChildFromContext(vm, ac, index); }, timeout);
  return wrap(vm, c);
}

static cpp11::sexp impl_jab_parent(SEXP el, double timeout) {
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  JOBJECT64 c = JabThread::get().call<JOBJECT64>(
      [vm, ac] { return JabThread::get().api.getAccessibleParentFromContext(vm, ac); }, timeout);
  return wrap(vm, c);
}

// Walk the tree under el (depth first, document order). Containers with more than
// max_children children (tables, long lists) are listed but not entered.
static cpp11::list impl_jab_walk(SEXP el, int max_depth, int max_nodes, int max_children, double timeout) {
  using namespace cpp11::literals;
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 root = p->ac;
  struct Node { Info i; JOBJECT64 ac; int depth; int parent; std::string path; };
  std::vector<Node> nodes = JabThread::get().call<std::vector<Node>>([=] {
    std::vector<Node> out;
    struct Item { JOBJECT64 ac; int depth; int parent; std::string path; };
    std::vector<Item> stack{{root, 0, -1, ""}};
    while (!stack.empty() && static_cast<int>(out.size()) < max_nodes) {
      Item it = stack.back();
      stack.pop_back();
      Node n{read_info(vm, it.ac, true), it.ac, it.depth, it.parent, it.path};
      if (!n.i.ok) {
        if (it.ac != root) JabThread::get().api.releaseJavaObject(vm, it.ac);
        continue;
      }
      int me = static_cast<int>(out.size());
      out.push_back(n);
      if (it.depth >= max_depth || n.i.children <= 0 || n.i.children > max_children) continue;
      for (int k = n.i.children - 1; k >= 0; --k) {  // pushed in reverse: popped in order
        JOBJECT64 c = JabThread::get().api.getAccessibleChildFromContext(vm, it.ac, k);
        if (c == 0) continue;
        stack.push_back({c, it.depth + 1, me, it.path + (it.path.empty() ? "" : ".") + std::to_string(k)});
      }
    }
    for (auto& rest : stack) JabThread::get().api.releaseJavaObject(vm, rest.ac);
    return out;
  }, timeout);

  const R_xlen_t n = static_cast<R_xlen_t>(nodes.size());
  cpp11::writable::strings name(n), vname(n), desc(n), role(n), states(n), path(n);
  cpp11::writable::integers depth(n), parent(n), children(n), left(n), top(n), right(n), bottom(n);
  cpp11::writable::logicals action(n), text(n);
  cpp11::writable::list els(n);
  for (R_xlen_t k = 0; k < n; ++k) {
    const Node& d = nodes[static_cast<size_t>(k)];
    name[k] = d.i.name;
    vname[k] = d.i.virtual_name;
    desc[k] = d.i.description;
    role[k] = d.i.role;
    states[k] = d.i.states;
    path[k] = d.path;
    depth[k] = d.depth;
    parent[k] = d.parent < 0 ? NA_INTEGER : d.parent + 1;
    children[k] = d.i.children;
    left[k] = d.i.x;
    top[k] = d.i.y;
    right[k] = d.i.x + d.i.w;
    bottom[k] = d.i.y + d.i.h;
    action[k] = d.i.has_action;
    text[k] = d.i.has_text;
    // The root's reference belongs to its own R object; give the walk's copy a 0 so that
    // dropping it releases nothing.
    els[k] = d.ac == root ? wrap(vm, 0) : wrap(vm, d.ac);
  }
  return cpp11::writable::list({"name"_nm = name, "virtual_name"_nm = vname, "description"_nm = desc,
                                "role"_nm = role, "states"_nm = states, "path"_nm = path,
                                "depth"_nm = depth, "parent"_nm = parent, "children"_nm = children,
                                "left"_nm = left, "top"_nm = top, "right"_nm = right, "bottom"_nm = bottom,
                                "has_action"_nm = action, "has_text"_nm = text, "elements"_nm = els});
}

static bool impl_jab_do_action(SEXP el, std::string action, double timeout) {
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  std::wstring w = to_wide(action);
  return JabThread::get().call<bool>([vm, ac, w] {
    Api& a = JabThread::get().api;
    std::wstring name = w;
    if (name.empty()) {
      auto acts = std::make_unique<AccessibleActions>();
      if (!a.getAccessibleActions(vm, ac, acts.get()) || acts->actionsCount < 1) return false;
      name = acts->actionInfo[0].name;
    }
    AccessibleActionsToDo todo{};
    todo.actionsCount = 1;
    wcsncpy(todo.actions[0].name, name.c_str(), kShortString - 1);
    jint failure = -1;
    return a.doAccessibleActions(vm, ac, &todo, &failure) != 0;
  }, timeout);
}

static bool impl_jab_set_text(SEXP el, std::string text, double timeout) {
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  std::wstring w = to_wide(text);
  return JabThread::get().call<bool>(
      [vm, ac, w] { return JabThread::get().api.setTextContents(vm, ac, w.c_str()) != 0; }, timeout);
}

static bool impl_jab_focus(SEXP el, double timeout) {
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  return JabThread::get().call<bool>([vm, ac] { return JabThread::get().api.requestFocus(vm, ac) != 0; },
                                     timeout);
}

static bool impl_jab_select_child(SEXP el, int index, bool clear, double timeout) {
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  return JabThread::get().call<bool>([vm, ac, index, clear] {
    Api& a = JabThread::get().api;
    if (clear) a.clearAccessibleSelectionFromContext(vm, ac);
    a.addAccessibleSelectionFromContext(vm, ac, index);
    return true;
  }, timeout);
}

static cpp11::list impl_jab_table_info(SEXP el, double timeout) {
  using namespace cpp11::literals;
  JabRef* p = deref(el);
  long vm = p->vm;
  JOBJECT64 ac = p->ac;
  AccessibleTableInfo t = JabThread::get().call<AccessibleTableInfo>([vm, ac] {
    AccessibleTableInfo out{};
    if (!JabThread::get().api.getAccessibleTableInfo(vm, ac, &out)) out.rowCount = -1;
    return out;
  }, timeout);
  if (t.rowCount < 0) cpp11::stop("This Java element is not a table (getAccessibleTableInfo failed).");
  // caption/summary/context references are not kept; the table reference is.
  JabThread::get().post([vm, t] {
    Api& a = JabThread::get().api;
    if (t.caption) a.releaseJavaObject(vm, t.caption);
    if (t.summary) a.releaseJavaObject(vm, t.summary);
    if (t.accessibleContext) a.releaseJavaObject(vm, t.accessibleContext);
  });
  return cpp11::writable::list({"rows"_nm = t.rowCount, "columns"_nm = t.columnCount,
                                "table"_nm = wrap(vm, t.accessibleTable)});
}

static cpp11::list impl_jab_table_cell(SEXP table, int row, int column, double timeout) {
  using namespace cpp11::literals;
  JabRef* p = deref(table);
  long vm = p->vm;
  JOBJECT64 at = p->ac;
  struct R { bool ok = false; AccessibleTableCellInfo c{}; Info i; };
  R r = JabThread::get().call<R>([vm, at, row, column] {
    R out;
    out.ok = JabThread::get().api.getAccessibleTableCellInfo(vm, at, row, column, &out.c) != 0 &&
             out.c.accessibleContext != 0;
    if (out.ok) out.i = read_info(vm, out.c.accessibleContext, false);
    return out;
  }, timeout);
  if (!r.ok) cpp11::stop("No cell at row %d, column %d.", row, column);
  return cpp11::writable::list({"name"_nm = r.i.name, "selected"_nm = r.c.isSelected != 0,
                                "row"_nm = r.c.row, "column"_nm = r.c.column, "index"_nm = r.c.index,
                                "left"_nm = r.i.x, "top"_nm = r.i.y, "right"_nm = r.i.x + r.i.w,
                                "bottom"_nm = r.i.y + r.i.h, "element"_nm = wrap(vm, r.c.accessibleContext)});
}

static cpp11::list impl_jab_version(SEXP el, double timeout) {
  using namespace cpp11::literals;
  JabRef* p = deref(el);
  long vm = p->vm;
  struct R { bool ok = false; AccessBridgeVersionInfo v{}; };
  R r = JabThread::get().call<R>([vm] {
    R out;
    out.ok = JabThread::get().api.getVersionInfo(vm, &out.v) != 0;
    return out;
  }, timeout);
  if (!r.ok) cpp11::stop("getVersionInfo failed.");
  return cpp11::writable::list({"vm"_nm = to_utf8(r.v.VMversion),
                                "bridge_class"_nm = to_utf8(r.v.bridgeJavaClassVersion),
                                "bridge_java_dll"_nm = to_utf8(r.v.bridgeJavaDLLVersion),
                                "bridge_windows_dll"_nm = to_utf8(r.v.bridgeWinDLLVersion)});
}

#endif  // _WIN32

// ---- registered entry points ----
[[cpp11::register]]
cpp11::list cpp_jab_start(std::string dll, double timeout) {
#ifdef _WIN32
  return impl_jab_start(dll, timeout);
#else
  (void)dll;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
bool cpp_jab_started() {
#ifdef _WIN32
  return impl_jab_started();
#else
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
bool cpp_jab_is_java_window(double hwnd, double timeout) {
#ifdef _WIN32
  return impl_jab_is_java_window(hwnd, timeout);
#else
  (void)hwnd;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::sexp cpp_jab_from_hwnd(double hwnd, double timeout) {
#ifdef _WIN32
  return impl_jab_from_hwnd(hwnd, timeout);
#else
  (void)hwnd;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::sexp cpp_jab_focused(double hwnd, double timeout) {
#ifdef _WIN32
  return impl_jab_focused(hwnd, timeout);
#else
  (void)hwnd;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::list cpp_jab_info(SEXP el, double timeout) {
#ifdef _WIN32
  return impl_jab_info(el, timeout);
#else
  (void)el;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::sexp cpp_jab_child(SEXP el, int index, double timeout) {
#ifdef _WIN32
  return impl_jab_child(el, index, timeout);
#else
  (void)el;
  (void)index;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::sexp cpp_jab_parent(SEXP el, double timeout) {
#ifdef _WIN32
  return impl_jab_parent(el, timeout);
#else
  (void)el;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::list cpp_jab_walk(SEXP el, int max_depth, int max_nodes, int max_children, double timeout) {
#ifdef _WIN32
  return impl_jab_walk(el, max_depth, max_nodes, max_children, timeout);
#else
  (void)el;
  (void)max_depth;
  (void)max_nodes;
  (void)max_children;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
bool cpp_jab_do_action(SEXP el, std::string action, double timeout) {
#ifdef _WIN32
  return impl_jab_do_action(el, action, timeout);
#else
  (void)el;
  (void)action;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
bool cpp_jab_set_text(SEXP el, std::string text, double timeout) {
#ifdef _WIN32
  return impl_jab_set_text(el, text, timeout);
#else
  (void)el;
  (void)text;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
bool cpp_jab_focus(SEXP el, double timeout) {
#ifdef _WIN32
  return impl_jab_focus(el, timeout);
#else
  (void)el;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
bool cpp_jab_select_child(SEXP el, int index, bool clear, double timeout) {
#ifdef _WIN32
  return impl_jab_select_child(el, index, clear, timeout);
#else
  (void)el;
  (void)index;
  (void)clear;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::list cpp_jab_table_info(SEXP el, double timeout) {
#ifdef _WIN32
  return impl_jab_table_info(el, timeout);
#else
  (void)el;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::list cpp_jab_table_cell(SEXP table, int row, int column, double timeout) {
#ifdef _WIN32
  return impl_jab_table_cell(table, row, column, timeout);
#else
  (void)table;
  (void)row;
  (void)column;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

[[cpp11::register]]
cpp11::list cpp_jab_version(SEXP el, double timeout) {
#ifdef _WIN32
  return impl_jab_version(el, timeout);
#else
  (void)el;
  (void)timeout;
  cpp11::stop("The Java Access Bridge is Windows-only.");
#endif
}

