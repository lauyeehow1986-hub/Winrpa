#ifndef R_NO_REMAP
#define R_NO_REMAP
#endif
#include <cpp11.hpp>
#include "mta_worker.h"
#include "winrpa_core.h"

#include <algorithm>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>
#include <cstdint>
#include <cstring>
#include <queue>
#include <regex>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#ifdef _WIN32

namespace winrpa {

struct ControlTypeEntry {
  CONTROLTYPEID id;
  const char* name;
};

constexpr ControlTypeEntry kControlTypes[] = {
    {UIA_ButtonControlTypeId, "Button"},
    {UIA_CalendarControlTypeId, "Calendar"},
    {UIA_CheckBoxControlTypeId, "CheckBox"},
    {UIA_ComboBoxControlTypeId, "ComboBox"},
    {UIA_EditControlTypeId, "Edit"},
    {UIA_HyperlinkControlTypeId, "Hyperlink"},
    {UIA_ImageControlTypeId, "Image"},
    {UIA_ListItemControlTypeId, "ListItem"},
    {UIA_ListControlTypeId, "List"},
    {UIA_MenuControlTypeId, "Menu"},
    {UIA_MenuBarControlTypeId, "MenuBar"},
    {UIA_MenuItemControlTypeId, "MenuItem"},
    {UIA_ProgressBarControlTypeId, "ProgressBar"},
    {UIA_RadioButtonControlTypeId, "RadioButton"},
    {UIA_ScrollBarControlTypeId, "ScrollBar"},
    {UIA_SliderControlTypeId, "Slider"},
    {UIA_SpinnerControlTypeId, "Spinner"},
    {UIA_StatusBarControlTypeId, "StatusBar"},
    {UIA_TabControlTypeId, "Tab"},
    {UIA_TabItemControlTypeId, "TabItem"},
    {UIA_TextControlTypeId, "Text"},
    {UIA_ToolBarControlTypeId, "ToolBar"},
    {UIA_ToolTipControlTypeId, "ToolTip"},
    {UIA_TreeControlTypeId, "Tree"},
    {UIA_TreeItemControlTypeId, "TreeItem"},
    {UIA_CustomControlTypeId, "Custom"},
    {UIA_GroupControlTypeId, "Group"},
    {UIA_ThumbControlTypeId, "Thumb"},
    {UIA_DataGridControlTypeId, "DataGrid"},
    {UIA_DataItemControlTypeId, "DataItem"},
    {UIA_DocumentControlTypeId, "Document"},
    {UIA_SplitButtonControlTypeId, "SplitButton"},
    {UIA_WindowControlTypeId, "Window"},
    {UIA_PaneControlTypeId, "Pane"},
    {UIA_HeaderControlTypeId, "Header"},
    {UIA_HeaderItemControlTypeId, "HeaderItem"},
    {UIA_TableControlTypeId, "Table"},
    {UIA_TitleBarControlTypeId, "TitleBar"},
    {UIA_SeparatorControlTypeId, "Separator"}
};

std::string control_type_to_string(CONTROLTYPEID id) {
  for (const auto& e : kControlTypes) {
    if (e.id == id) {
      return e.name;
    }
  }
  return "Unknown";
}

std::string hwnd_to_hex(UIA_HWND hwnd) {
  if (hwnd == nullptr) {
    return "";
  }
  const std::uintptr_t val = reinterpret_cast<std::uintptr_t>(hwnd);
  static constexpr char kHex[] = "0123456789ABCDEF";
  std::string digits;
  std::uintptr_t cur = val;
  do {
    digits.push_back(kHex[cur & 0xFU]);
    cur >>= 4U;
  } while (cur != 0U);
  std::reverse(digits.begin(), digits.end());
  return "0x" + digits;
}

namespace {

struct VariantGuard {
  VARIANT v;
  VariantGuard() { VariantInit(&v); }
  VariantGuard(const VariantGuard&) = delete;
  VariantGuard& operator=(const VariantGuard&) = delete;
  ~VariantGuard() { VariantClear(&v); }
};

std::string to_lower_ascii(std::string s) {
  for (char& ch : s) {
    ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
  }
  return s;
}

bool string_to_control_type(const std::string& name, CONTROLTYPEID& out_id) {
  const std::string target = to_lower_ascii(name);
  for (const auto& e : kControlTypes) {
    if (to_lower_ascii(e.name) == target) {
      out_id = e.id;
      return true;
    }
  }
  return false;
}

bool contains_icase_utf8(const std::string& haystack, const std::string& needle) {
  if (needle.empty()) {
    return true;
  }
  const std::string h = to_lower_ascii(haystack);
  const std::string n = to_lower_ascii(needle);
  return h.find(n) != std::string::npos;
}

bool match_field(
    const std::string& value,
    const std::string& pattern,
    bool use_regex,
    bool exact_when_plain,
    const std::wregex* compiled_re) {
  if (pattern.empty()) {
    return true;
  }
  if (use_regex && compiled_re != nullptr) {
    const std::wstring wval = utf8_to_wide(value);
    return std::regex_search(wval, *compiled_re);
  }
  if (exact_when_plain) {
    return to_lower_ascii(value) == to_lower_ascii(pattern);
  }
  return contains_icase_utf8(value, pattern);
}

ComPtr<IUIAutomationCacheRequest> make_standard_cache_request(
    IUIAutomation* uia, bool include_patterns) {
  ComPtr<IUIAutomationCacheRequest> req;
  if (FAILED(uia->CreateCacheRequest(req.put())) || !req) {
    throw std::runtime_error("Failed to create IUIAutomationCacheRequest.");
  }
  req->AddProperty(UIA_NamePropertyId);
  req->AddProperty(UIA_AutomationIdPropertyId);
  req->AddProperty(UIA_ControlTypePropertyId);
  req->AddProperty(UIA_ClassNamePropertyId);
  req->AddProperty(UIA_ProcessIdPropertyId);
  req->AddProperty(UIA_NativeWindowHandlePropertyId);
  req->AddProperty(UIA_BoundingRectanglePropertyId);
  req->AddProperty(UIA_IsEnabledPropertyId);
  if (include_patterns) {
    req->AddPattern(UIA_InvokePatternId);
    req->AddPattern(UIA_ValuePatternId);
    req->AddPattern(UIA_TogglePatternId);
    req->AddPattern(UIA_SelectionItemPatternId);
    req->AddPattern(UIA_ExpandCollapsePatternId);
    req->AddPattern(UIA_ScrollItemPatternId);
    req->AddPattern(UIA_GridPatternId);
    req->AddPattern(UIA_TablePatternId);
    req->AddPattern(UIA_WindowPatternId);
    req->AddPattern(UIA_ScrollPatternId);
    req->AddPattern(UIA_SelectionPatternId);
    req->AddPattern(UIA_ItemContainerPatternId);
    req->AddPattern(UIA_VirtualizedItemPatternId);
  }
  return req;
}

ComPtr<IUIAutomationCondition> make_bstr_prop_condition(
    IUIAutomation* uia,
    PROPERTYID prop_id,
    const std::string& utf8_val,
    bool ignore_case) {
  const std::wstring wide = utf8_to_wide(utf8_val);
  VariantGuard v;
  v.v.vt = VT_BSTR;
  v.v.bstrVal = SysAllocString(wide.c_str());
  if (v.v.bstrVal == nullptr) {
    throw std::runtime_error("SysAllocString allocation failed for UIA property condition.");
  }
  ComPtr<IUIAutomationCondition> cond;
  const PropertyConditionFlags flags =
      ignore_case ? PropertyConditionFlags_IgnoreCase : PropertyConditionFlags_None;
  if (FAILED(uia->CreatePropertyConditionEx(prop_id, v.v, flags, cond.put())) || !cond) {
    throw std::runtime_error("Failed to create UIA string property condition.");
  }
  return cond;
}

void and_condition(
    IUIAutomation* uia,
    ComPtr<IUIAutomationCondition>& acc,
    ComPtr<IUIAutomationCondition> next) {
  if (!next) {
    return;
  }
  if (!acc) {
    acc = std::move(next);
    return;
  }
  ComPtr<IUIAutomationCondition> combined;
  if (FAILED(uia->CreateAndCondition(acc.get(), next.get(), combined.put())) || !combined) {
    throw std::runtime_error("Failed to combine UIA conditions with AND.");
  }
  acc = std::move(combined);
}

struct CachedNodeData {
  std::string name;
  std::string automation_id;
  std::string control_type;
  std::string class_name;
  int pid = 0;
  std::string hwnd;
  int left = 0;
  int top = 0;
  int right = 0;
  int bottom = 0;
  bool enabled = false;
  std::vector<std::string> patterns;
};

CachedNodeData read_cached_node(IUIAutomationElement* el, bool read_patterns) {
  CachedNodeData d;
  if (el == nullptr) {
    return d;
  }
  BstrGuard b_name;
  if (SUCCEEDED(el->get_CachedName(b_name.put()))) {
    d.name = bstr_to_utf8(b_name.get());
  }
  BstrGuard b_aid;
  if (SUCCEEDED(el->get_CachedAutomationId(b_aid.put()))) {
    d.automation_id = bstr_to_utf8(b_aid.get());
  }
  CONTROLTYPEID ctype = 0;
  if (SUCCEEDED(el->get_CachedControlType(&ctype))) {
    d.control_type = control_type_to_string(ctype);
  }
  BstrGuard b_cls;
  if (SUCCEEDED(el->get_CachedClassName(b_cls.put()))) {
    d.class_name = bstr_to_utf8(b_cls.get());
  }
  int pid = 0;
  if (SUCCEEDED(el->get_CachedProcessId(&pid))) {
    d.pid = pid;
  }
  UIA_HWND hwnd = nullptr;
  if (SUCCEEDED(el->get_CachedNativeWindowHandle(&hwnd))) {
    d.hwnd = hwnd_to_hex(hwnd);
  }
  RECT rc{0, 0, 0, 0};
  if (SUCCEEDED(el->get_CachedBoundingRectangle(&rc))) {
    d.left = static_cast<int>(rc.left);
    d.top = static_cast<int>(rc.top);
    d.right = static_cast<int>(rc.right);
    d.bottom = static_cast<int>(rc.bottom);
  }
  BOOL en = FALSE;
  if (SUCCEEDED(el->get_CachedIsEnabled(&en))) {
    d.enabled = (en != FALSE);
  }
  if (read_patterns) {
    struct PatCheck {
      PATTERNID id;
      const char* name;
    };
    constexpr PatCheck kPats[] = {
        {UIA_InvokePatternId, "Invoke"},
        {UIA_ValuePatternId, "Value"},
        {UIA_TogglePatternId, "Toggle"},
        {UIA_SelectionItemPatternId, "SelectionItem"},
        {UIA_ExpandCollapsePatternId, "ExpandCollapse"},
        {UIA_ScrollItemPatternId, "ScrollItem"},
        {UIA_GridPatternId, "Grid"},
        {UIA_TablePatternId, "Table"},
        {UIA_WindowPatternId, "Window"},
        {UIA_ScrollPatternId, "Scroll"},
        {UIA_SelectionPatternId, "Selection"},
        {UIA_ItemContainerPatternId, "ItemContainer"},
        {UIA_VirtualizedItemPatternId, "VirtualizedItem"}
    };
    for (const auto& p : kPats) {
      ComPtr<IUnknown> pat;
      if (SUCCEEDED(el->GetCachedPattern(p.id, pat.put())) && pat) {
        d.patterns.emplace_back(p.name);
      }
    }
  }
  return d;
}

IUIAutomationElement* unwrap_element_or_stop(SEXP elem_xptr) {
  if (elem_xptr == R_NilValue || TYPEOF(elem_xptr) != EXTPTRSXP) {
    cpp11::stop("Expected a valid winrpa_element external pointer.");
  }
  UiaElementXPtr xptr(elem_xptr);
  UiaElementHandle* handle = xptr.get();
  if (handle == nullptr || handle->elem == nullptr) {
    cpp11::stop("Element handle is null or already released.");
  }
  return handle->elem;
}

HWND get_element_hwnd(IUIAutomationElement* el) {
  if (el == nullptr) {
    return nullptr;
  }
  UIA_HWND raw_hwnd = nullptr;
  if (FAILED(el->get_CurrentNativeWindowHandle(&raw_hwnd)) || raw_hwnd == nullptr) {
    return nullptr;
  }
  HWND hwnd = reinterpret_cast<HWND>(raw_hwnd);
  return IsWindow(hwnd) ? hwnd : nullptr;
}

// ---- pattern actions with a time limit -----------------------------------
// Win32 UIA proxies carry out Invoke/Select/Toggle/Expand by sending window
// messages to the target and waiting for the reply. When the target answers
// the action by opening a modal dialog (a message box, a Save As dialog), the
// reply only comes once the dialog closes, so the call blocks -- and on the
// shared MTA worker it would block every later UIA call too, including the one
// that should answer the dialog. Each action therefore runs on its own MTA
// thread; after `timeout_ms` the caller gets "pending" and carries on.

struct PatternOpResult {
  bool ok = false;
  bool pending = false;
  std::string error;
  std::string value;
};

namespace {

struct PatternCall {
  std::mutex mu;
  std::condition_variable cv;
  bool done = false;
  PatternOpResult res;
  std::function<PatternOpResult(IUIAutomationElement*)> fn;
  IUIAutomationElement* el = nullptr;
  HMODULE module = nullptr;
};

DWORD WINAPI pattern_call_thread(LPVOID param) {
  auto* holder = static_cast<std::shared_ptr<PatternCall>*>(param);
  std::shared_ptr<PatternCall> call = *holder;
  delete holder;
  HMODULE mod = call->module;
  const HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  PatternOpResult r;
  try {
    r = call->fn(call->el);
  } catch (...) {
    r.ok = false;
    r.error = "UI Automation action raised an exception.";
  }
  call->el->Release();
  call->el = nullptr;
  call->fn = nullptr;
  if (SUCCEEDED(co)) {
    CoUninitialize();
  }
  {
    std::lock_guard<std::mutex> lock(call->mu);
    call->res = std::move(r);
    call->done = true;
  }
  call->cv.notify_all();
  call.reset();
  // The thread holds a reference on this DLL so that unloading the package
  // while an action is still blocked cannot unmap the code it returns into.
  if (mod != nullptr) {
    FreeLibraryAndExitThread(mod, 0);
  }
  return 0;
}

}  // namespace

PatternOpResult run_pattern_action(
    IUIAutomationElement* el,
    int timeout_ms,
    std::function<PatternOpResult(IUIAutomationElement*)> fn) {
  auto call = std::make_shared<PatternCall>();
  call->fn = std::move(fn);
  el->AddRef();
  call->el = el;
  GetModuleHandleExW(
      GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
      reinterpret_cast<LPCWSTR>(&pattern_call_thread), &call->module);
  auto* holder = new std::shared_ptr<PatternCall>(call);
  HANDLE th = CreateThread(nullptr, 0, pattern_call_thread, holder, 0, nullptr);
  if (th == nullptr) {
    delete holder;
    el->Release();
    call->el = nullptr;
    if (call->module != nullptr) {
      FreeLibrary(call->module);
    }
    PatternOpResult r;
    r.error = "Could not start a thread for the UI Automation action.";
    return r;
  }
  CloseHandle(th);
  std::unique_lock<std::mutex> lock(call->mu);
  const bool finished = call->cv.wait_for(
      lock, std::chrono::milliseconds(timeout_ms > 0 ? timeout_ms : 1),
      [&call] { return call->done; });
  if (!finished) {
    PatternOpResult r;
    r.ok = true;
    r.pending = true;
    return r;
  }
  return call->res;
}

// Visible top-level windows. With owned_only, just those that have an owner
// (message boxes, Save As and other modal dialogs), which UI Automation
// usually lists under their owner window rather than under the desktop root.
// The full list is the fallback when the desktop root cannot be enumerated
// (this happens while another UI Automation call into a busy app is pending).
std::vector<HWND> top_level_windows(bool owned_only) {
  struct Ctx {
    bool owned_only;
    std::vector<HWND> out;
  } ctx{owned_only, {}};
  EnumWindows(
      [](HWND h, LPARAM lp) -> BOOL {
        auto* c = reinterpret_cast<Ctx*>(lp);
        if (IsWindowVisible(h) != FALSE &&
            (!c->owned_only || GetWindow(h, GW_OWNER) != nullptr)) {
          c->out.push_back(h);
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&ctx));
  return ctx.out;
}

HWND cached_hwnd(IUIAutomationElement* el) {
  UIA_HWND raw = nullptr;
  if (el == nullptr || FAILED(el->get_CachedNativeWindowHandle(&raw))) {
    return nullptr;
  }
  return reinterpret_cast<HWND>(raw);
}

struct RawElementBag {
  std::vector<IUIAutomationElement*> ptrs;
  RawElementBag() = default;
  RawElementBag(const RawElementBag&) = delete;
  RawElementBag& operator=(const RawElementBag&) = delete;
  ~RawElementBag() {
    for (IUIAutomationElement* p : ptrs) {
      if (p != nullptr) {
        MtaComWorker::instance().post([p]() { p->Release(); });
      }
    }
  }
};

SEXP wrap_single_element(IUIAutomationElement* raw_ptr) {
  if (raw_ptr == nullptr) {
    return R_NilValue;
  }
  auto* handle = new UiaElementHandle{raw_ptr};
  UiaElementXPtr xptr(handle);
  return xptr;
}

}  // namespace

}  // namespace winrpa

#endif  // _WIN32

#ifdef _WIN32
namespace {
// A failed subtree search, in words. UIA gives up on one cross-process call after its
// transaction timeout (20 s by default); a grid with every row realised can exceed it.
std::string subtree_error(HRESULT hr) {
  char buf[64];
  std::snprintf(buf, sizeof(buf), "HRESULT 0x%08lX", static_cast<unsigned long>(hr));
  if (hr == static_cast<HRESULT>(0x80131505L)) {
    return std::string("UIA subtree query timed out (") + buf + "): the app took longer than UI " +
           "Automation's transaction timeout to answer. Search a smaller container, or for a " +
           "large grid or list use rpa_find_item(), rpa_grid_cell() or rpa_read_table(). To reach " +
           "one control without listing its container, use rpa_element_at().";
  }
  return std::string("UIA subtree query failed (") + buf + ").";
}
}  // namespace
#endif  // _WIN32

[[cpp11::register]]
cpp11::writable::data_frame cpp_uia_list_windows() {
#ifdef _WIN32
  struct WindowListRes {
    bool ok = false;
    std::string error;
    std::vector<winrpa::CachedNodeData> items;
  };

  auto res = winrpa::MtaComWorker::instance().submit([](IUIAutomation* uia) -> WindowListRes {
    WindowListRes out;
    try {
      winrpa::ComPtr<IUIAutomationElement> root;
      if (FAILED(uia->GetRootElement(root.put())) || !root) {
        out.error = "Failed to acquire UIA desktop root element.";
        return out;
      }
      auto cache_req = winrpa::make_standard_cache_request(uia, false);
      winrpa::ComPtr<IUIAutomationCondition> cond;
      if (FAILED(uia->CreateTrueCondition(cond.put())) || !cond) {
        out.error = "Failed to create UIA true condition.";
        return out;
      }
      winrpa::ComPtr<IUIAutomationElementArray> arr;
      const bool root_ok = SUCCEEDED(root->FindAllBuildCache(
                               TreeScope_Children, cond.get(), cache_req.get(), arr.put())) &&
                           arr;
      int len = 0;
      if (root_ok) {
        arr->get_Length(&len);
      }
      out.items.reserve(static_cast<std::size_t>(len > 0 ? len : 0));
      std::vector<HWND> seen;
      for (int i = 0; i < len; ++i) {
        winrpa::ComPtr<IUIAutomationElement> el;
        if (SUCCEEDED(arr->GetElement(i, el.put())) && el) {
          seen.push_back(winrpa::cached_hwnd(el.get()));
          out.items.push_back(winrpa::read_cached_node(el.get(), false));
        }
      }
      for (HWND h : winrpa::top_level_windows(root_ok)) {
        if (std::find(seen.begin(), seen.end(), h) != seen.end()) {
          continue;
        }
        winrpa::ComPtr<IUIAutomationElement> el;
        if (SUCCEEDED(uia->ElementFromHandleBuildCache(
                reinterpret_cast<UIA_HWND>(h), cache_req.get(), el.put())) &&
            el) {
          out.items.push_back(winrpa::read_cached_node(el.get(), false));
        }
      }
      out.ok = true;
    } catch (const std::exception& e) {
      out.error = e.what();
    }
    return out;
  });

  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }

  const R_xlen_t n = static_cast<R_xlen_t>(res.items.size());
  cpp11::writable::strings names(n);
  cpp11::writable::strings class_names(n);
  cpp11::writable::strings automation_ids(n);
  cpp11::writable::strings control_types(n);
  cpp11::writable::integers pids(n);
  cpp11::writable::strings hwnds(n);
  cpp11::writable::integers lefts(n);
  cpp11::writable::integers tops(n);
  cpp11::writable::integers rights(n);
  cpp11::writable::integers bottoms(n);
  cpp11::writable::logicals enabled(n);

  for (R_xlen_t i = 0; i < n; ++i) {
    const auto& it = res.items[static_cast<std::size_t>(i)];
    names[i] = it.name;
    class_names[i] = it.class_name;
    automation_ids[i] = it.automation_id;
    control_types[i] = it.control_type;
    pids[i] = it.pid;
    hwnds[i] = it.hwnd;
    lefts[i] = it.left;
    tops[i] = it.top;
    rights[i] = it.right;
    bottoms[i] = it.bottom;
    enabled[i] = it.enabled;
  }

  using namespace cpp11::literals;
  return cpp11::writable::data_frame({
      "name"_nm = names,
      "class_name"_nm = class_names,
      "automation_id"_nm = automation_ids,
      "control_type"_nm = control_types,
      "pid"_nm = pids,
      "hwnd"_nm = hwnds,
      "left"_nm = lefts,
      "top"_nm = tops,
      "right"_nm = rights,
      "bottom"_nm = bottoms,
      "enabled"_nm = enabled
  });
#else
  winrpa::require_windows_or_stop("cpp_uia_list_windows()");
  return cpp11::writable::data_frame(static_cast<SEXP>(cpp11::writable::list()));
#endif
}

[[cpp11::register]]
SEXP cpp_uia_find_window(
    std::string title, std::string class_name, int pid, bool use_regex) {
#ifdef _WIN32
  std::wregex title_re;
  std::wregex cls_re;
  if (use_regex) {
    try {
      if (!title.empty()) {
        title_re.assign(winrpa::utf8_to_wide(title));
      }
      if (!class_name.empty()) {
        cls_re.assign(winrpa::utf8_to_wide(class_name));
      }
    } catch (const std::regex_error& e) {
      cpp11::stop("Invalid regular expression in window selector: %s", e.what());
    }
  }

  struct FindWinRes {
    bool ok = false;
    std::string error;
    IUIAutomationElement* found = nullptr;
  };

  auto res = winrpa::MtaComWorker::instance().submit([&](IUIAutomation* uia) -> FindWinRes {
    FindWinRes out;
    try {
      winrpa::ComPtr<IUIAutomationElement> root;
      if (FAILED(uia->GetRootElement(root.put())) || !root) {
        out.error = "Failed to acquire UIA desktop root element.";
        return out;
      }
      auto cache_req = winrpa::make_standard_cache_request(uia, false);
      winrpa::ComPtr<IUIAutomationCondition> cond;
      if (FAILED(uia->CreateTrueCondition(cond.put())) || !cond) {
        out.error = "Failed to create UIA true condition.";
        return out;
      }
      winrpa::ComPtr<IUIAutomationElementArray> arr;
      const bool root_ok = SUCCEEDED(root->FindAllBuildCache(
                               TreeScope_Children, cond.get(), cache_req.get(), arr.put())) &&
                           arr;
      int len = 0;
      if (root_ok) {
        arr->get_Length(&len);
      }
      winrpa::ComPtr<IUIAutomationElement> first_any;
      std::vector<HWND> owned;
      bool owned_loaded = false;
      for (int i = 0;; ++i) {
        winrpa::ComPtr<IUIAutomationElement> el;
        if (i < len) {
          if (FAILED(arr->GetElement(i, el.put())) || !el) {
            continue;
          }
        } else {
          // Then the owned windows (dialogs), which are not root children;
          // or every top-level window when the root could not be listed.
          if (!owned_loaded) {
            owned = winrpa::top_level_windows(root_ok);
            owned_loaded = true;
          }
          const std::size_t k = static_cast<std::size_t>(i - len);
          if (k >= owned.size()) {
            break;
          }
          if (FAILED(uia->ElementFromHandleBuildCache(
                  reinterpret_cast<UIA_HWND>(owned[k]), cache_req.get(), el.put())) ||
              !el) {
            continue;
          }
        }
        const auto info = winrpa::read_cached_node(el.get(), false);
        if (pid > 0 && info.pid != pid) {
          continue;
        }
        if (!winrpa::match_field(
                info.name, title, use_regex, false,
                (!title.empty() && use_regex) ? &title_re : nullptr)) {
          continue;
        }
        if (!winrpa::match_field(
                info.class_name, class_name, use_regex, false,
                (!class_name.empty() && use_regex) ? &cls_re : nullptr)) {
          continue;
        }
        UIA_HWND raw_hwnd = nullptr;
        el->get_CachedNativeWindowHandle(&raw_hwnd);
        const bool is_vis =
            (raw_hwnd == nullptr || IsWindowVisible(reinterpret_cast<HWND>(raw_hwnd)) != FALSE) &&
            info.right > info.left && info.bottom > info.top;
        if (is_vis) {
          out.found = el.detach();
          break;
        }
        if (!first_any) {
          first_any = std::move(el);
        }
      }
      if (out.found == nullptr && first_any) {
        out.found = first_any.detach();
      }
      out.ok = true;
    } catch (const std::exception& e) {
      out.error = e.what();
    }
    return out;
  });

  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }
  return winrpa::wrap_single_element(res.found);
#else
  (void)title;
  (void)class_name;
  (void)pid;
  (void)use_regex;
  winrpa::require_windows_or_stop("cpp_uia_find_window()");
  return R_NilValue;
#endif
}

// The processes of the visible windows that match, from Windows' own list: UI Automation leaves
// the main window of an app with more rights than R out of its list. GetWindowTextW reads
// another process's title without sending it a message.
[[cpp11::register]]
std::vector<int> cpp_window_pids(std::string title, std::string class_name, int pid, bool use_regex) {
  std::vector<int> out;
#ifdef _WIN32
  std::wregex title_re;
  std::wregex cls_re;
  if (use_regex) {
    try {
      title_re.assign(winrpa::utf8_to_wide(title));
      cls_re.assign(winrpa::utf8_to_wide(class_name));
    } catch (const std::regex_error& e) {
      cpp11::stop("Invalid regular expression in window selector: %s", e.what());
    }
  }
  for (HWND h : winrpa::top_level_windows(false)) {
    DWORD owner = 0;
    GetWindowThreadProcessId(h, &owner);
    const int id = static_cast<int>(owner);
    if (id == 0 || (pid > 0 && id != pid) || std::find(out.begin(), out.end(), id) != out.end()) {
      continue;
    }
    wchar_t text[512] = L"";
    wchar_t cls[256] = L"";
    GetWindowTextW(h, text, 512);
    GetClassNameW(h, cls, 256);
    if (winrpa::match_field(winrpa::wide_to_utf8(text), title, use_regex, false, use_regex ? &title_re : nullptr) &&
        winrpa::match_field(winrpa::wide_to_utf8(cls), class_name, use_regex, false, use_regex ? &cls_re : nullptr)) {
      out.push_back(id);
    }
  }
#else
  (void)title;
  (void)class_name;
  (void)pid;
  (void)use_regex;
  winrpa::require_windows_or_stop("cpp_window_pids()");
#endif
  return out;
}

[[cpp11::register]]
cpp11::writable::list cpp_uia_find_elements(
    SEXP parent_xptr,
    std::string name,
    std::string automation_id,
    std::string control_type,
    std::string class_name,
    bool use_regex,
    bool exact,
    int max_results,
    int max_depth) {
#ifdef _WIN32
  IUIAutomationElement* parent_raw = nullptr;
  if (parent_xptr != R_NilValue) {
    parent_raw = winrpa::unwrap_element_or_stop(parent_xptr);
  }

  CONTROLTYPEID ctype_id = 0;
  const bool has_ctype = !control_type.empty();
  if (has_ctype && !winrpa::string_to_control_type(control_type, ctype_id)) {
    cpp11::stop("Unknown UIA control_type: '%s'.", control_type.c_str());
  }
  const std::string ctype_lower = winrpa::to_lower_ascii(control_type);

  std::wregex name_re;
  std::wregex aid_re;
  std::wregex cls_re;
  if (use_regex) {
    try {
      if (!name.empty()) name_re.assign(winrpa::utf8_to_wide(name));
      if (!automation_id.empty()) aid_re.assign(winrpa::utf8_to_wide(automation_id));
      if (!class_name.empty()) cls_re.assign(winrpa::utf8_to_wide(class_name));
    } catch (const std::regex_error& e) {
      cpp11::stop("Invalid regular expression in element selector: %s", e.what());
    }
  }

  const int limit = max_results <= 0 ? 100 : (max_results > 1000 ? 1000 : max_results);
  const bool bounded_depth = max_depth >= 0;
  const int depth_cap = bounded_depth ? (max_depth > 32 ? 32 : max_depth) : 0;

  auto matches_node = [&](const winrpa::CachedNodeData& info, bool check_ctype) -> bool {
    if (check_ctype && has_ctype && winrpa::to_lower_ascii(info.control_type) != ctype_lower) {
      return false;
    }
    if (!winrpa::match_field(
            info.name, name, use_regex, exact,
            (!name.empty() && use_regex) ? &name_re : nullptr)) {
      return false;
    }
    if (!winrpa::match_field(
            info.automation_id, automation_id, use_regex, true,
            (!automation_id.empty() && use_regex) ? &aid_re : nullptr)) {
      return false;
    }
    if (!winrpa::match_field(
            info.class_name, class_name, use_regex, exact,
            (!class_name.empty() && use_regex) ? &cls_re : nullptr)) {
      return false;
    }
    return true;
  };

  struct FindElemsRes {
    bool ok = false;
    std::string error;
    std::vector<IUIAutomationElement*> elems;
  };

  auto res = winrpa::MtaComWorker::instance().submit([&](IUIAutomation* uia) -> FindElemsRes {
    FindElemsRes out;
    try {
      winrpa::ComPtr<IUIAutomationElement> scope_root;
      if (parent_raw != nullptr) {
        parent_raw->AddRef();
        scope_root.reset(parent_raw);
      } else {
        if (FAILED(uia->GetRootElement(scope_root.put())) || !scope_root) {
          out.error = "Failed to acquire UIA desktop root element.";
          return out;
        }
      }

      auto cache_req = winrpa::make_standard_cache_request(uia, false);

      if (bounded_depth) {
        winrpa::ComPtr<IUIAutomationTreeWalker> walker;
        if (FAILED(uia->get_ControlViewWalker(walker.put())) || !walker) {
          out.error = "Failed to acquire UIA ControlViewWalker.";
          return out;
        }
        winrpa::ComPtr<IUIAutomationElement> cached_root;
        if (FAILED(scope_root->BuildUpdatedCache(cache_req.get(), cached_root.put())) ||
            !cached_root) {
          out.error = "Failed to cache root element for UIA search.";
          return out;
        }
        std::queue<std::pair<winrpa::ComPtr<IUIAutomationElement>, int>> q;
        q.push({std::move(cached_root), 0});
        while (!q.empty() && static_cast<int>(out.elems.size()) < limit) {
          if (winrpa::g_abort_requested.load(std::memory_order_acquire)) {
            throw std::runtime_error("UI element search aborted by emergency kill-switch.");
          }
          auto item = std::move(q.front());
          q.pop();
          winrpa::ComPtr<IUIAutomationElement> node = std::move(item.first);
          const int depth = item.second;
          const auto info = winrpa::read_cached_node(node.get(), false);
          if (matches_node(info, true)) {
            node->AddRef();
            out.elems.push_back(node.get());
            if (static_cast<int>(out.elems.size()) >= limit) {
              break;
            }
          }
          if (depth < depth_cap) {
            winrpa::ComPtr<IUIAutomationElement> child;
            if (SUCCEEDED(walker->GetFirstChildElementBuildCache(
                    node.get(), cache_req.get(), child.put()))) {
              while (child) {
                if (winrpa::g_abort_requested.load(std::memory_order_acquire)) {
                  throw std::runtime_error("UI element search aborted by emergency kill-switch.");
                }
                winrpa::ComPtr<IUIAutomationElement> next;
                walker->GetNextSiblingElementBuildCache(
                    child.get(), cache_req.get(), next.put());
                q.push({std::move(child), depth + 1});
                child = std::move(next);
              }
            }
          }
        }
        out.ok = true;
        return out;
      }

      // Unbounded subtree search: push exact / ControlType predicates server-side.
      winrpa::ComPtr<IUIAutomationCondition> cond;
      if (has_ctype) {
        winrpa::VariantGuard v;
        v.v.vt = VT_I4;
        v.v.lVal = ctype_id;
        winrpa::ComPtr<IUIAutomationCondition> ctype_cond;
        if (FAILED(uia->CreatePropertyCondition(
                UIA_ControlTypePropertyId, v.v, ctype_cond.put())) ||
            !ctype_cond) {
          out.error = "Failed to create UIA ControlType condition.";
          return out;
        }
        winrpa::and_condition(uia, cond, std::move(ctype_cond));
      }
      if (!use_regex && !automation_id.empty()) {
        winrpa::and_condition(
            uia, cond,
            winrpa::make_bstr_prop_condition(
                uia, UIA_AutomationIdPropertyId, automation_id, true));
      }
      if (!use_regex && exact && !name.empty()) {
        winrpa::and_condition(
            uia, cond,
            winrpa::make_bstr_prop_condition(uia, UIA_NamePropertyId, name, true));
      }
      if (!use_regex && exact && !class_name.empty()) {
        winrpa::and_condition(
            uia, cond,
            winrpa::make_bstr_prop_condition(uia, UIA_ClassNamePropertyId, class_name, true));
      }
      if (!cond) {
        if (FAILED(uia->CreateTrueCondition(cond.put())) || !cond) {
          out.error = "Failed to create UIA true condition.";
          return out;
        }
      }

      const bool all_server_side =
          !use_regex && (name.empty() || exact) && (class_name.empty() || exact);

      if (limit == 1 && all_server_side) {
        winrpa::ComPtr<IUIAutomationElement> found;
        const HRESULT hr = scope_root->FindFirstBuildCache(
            TreeScope_SubTree, cond.get(), cache_req.get(), found.put());
        if (FAILED(hr)) {
          out.error = subtree_error(hr);
          return out;
        }
        if (found) {
          out.elems.push_back(found.detach());
        }
        out.ok = true;
        return out;
      }

      winrpa::ComPtr<IUIAutomationElementArray> arr;
      const HRESULT hr_all = scope_root->FindAllBuildCache(
          TreeScope_SubTree, cond.get(), cache_req.get(), arr.put());
      if (FAILED(hr_all) || !arr) {
        out.error = subtree_error(hr_all);
        return out;
      }

      int len = 0;
      arr->get_Length(&len);
      for (int i = 0; i < len; ++i) {
        if (winrpa::g_abort_requested.load(std::memory_order_acquire)) {
          throw std::runtime_error("UI element search aborted by emergency kill-switch.");
        }
        if (static_cast<int>(out.elems.size()) >= limit) {
          break;
        }
        winrpa::ComPtr<IUIAutomationElement> el;
        if (FAILED(arr->GetElement(i, el.put())) || !el) {
          continue;
        }
        const auto info = winrpa::read_cached_node(el.get(), false);
        if (!matches_node(info, false)) {
          continue;
        }
        out.elems.push_back(el.detach());
      }
      out.ok = true;
    } catch (const std::exception& e) {
      for (IUIAutomationElement* p : out.elems) {
        if (p != nullptr) {
          p->Release();
        }
      }
      out.elems.clear();
      out.error = e.what();
    }
    return out;
  });

  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }

  winrpa::RawElementBag bag;
  bag.ptrs = std::move(res.elems);

  cpp11::writable::list r_list(static_cast<R_xlen_t>(bag.ptrs.size()));
  for (std::size_t i = 0; i < bag.ptrs.size(); ++i) {
    IUIAutomationElement* raw = bag.ptrs[i];
    bag.ptrs[i] = nullptr;
    r_list[static_cast<R_xlen_t>(i)] = winrpa::wrap_single_element(raw);
  }
  return r_list;
#else
  (void)parent_xptr;
  (void)name;
  (void)automation_id;
  (void)control_type;
  (void)class_name;
  (void)use_regex;
  (void)exact;
  (void)max_results;
  (void)max_depth;
  winrpa::require_windows_or_stop("cpp_uia_find_elements()");
  return cpp11::writable::list();
#endif
}

[[cpp11::register]]
cpp11::writable::list cpp_uia_element_info(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);

  struct InfoRes {
    bool ok = false;
    std::string error;
    winrpa::CachedNodeData data;
  };

  auto res = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation* uia) -> InfoRes {
    InfoRes out;
    try {
      auto cache_req = winrpa::make_standard_cache_request(uia, true);
      winrpa::ComPtr<IUIAutomationElement> updated;
      if (FAILED(el_raw->BuildUpdatedCache(cache_req.get(), updated.put())) || !updated) {
        out.error = "Element is no longer valid or detached from UI tree.";
        return out;
      }
      out.data = winrpa::read_cached_node(updated.get(), true);
      out.ok = true;
    } catch (const std::exception& e) {
      out.error = e.what();
    }
    return out;
  });

  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }

  cpp11::writable::strings pats(static_cast<R_xlen_t>(res.data.patterns.size()));
  for (std::size_t i = 0; i < res.data.patterns.size(); ++i) {
    pats[static_cast<R_xlen_t>(i)] = res.data.patterns[i];
  }

  using namespace cpp11::literals;
  return cpp11::writable::list({
      "name"_nm = res.data.name,
      "automation_id"_nm = res.data.automation_id,
      "control_type"_nm = res.data.control_type,
      "class_name"_nm = res.data.class_name,
      "pid"_nm = res.data.pid,
      "hwnd"_nm = res.data.hwnd,
      "left"_nm = res.data.left,
      "top"_nm = res.data.top,
      "right"_nm = res.data.right,
      "bottom"_nm = res.data.bottom,
      "enabled"_nm = res.data.enabled,
      "patterns"_nm = pats
  });
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_element_info()");
  return cpp11::writable::list();
#endif
}

[[cpp11::register]]
cpp11::writable::data_frame cpp_uia_snapshot_tree(
    SEXP elem_xptr, int max_depth, int max_nodes) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = nullptr;
  if (elem_xptr != R_NilValue) {
    el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  }
  const int depth_cap = max_depth < 0 ? 0 : (max_depth > 32 ? 32 : max_depth);
  const int nodes_cap = max_nodes <= 0 ? 200 : (max_nodes > 5000 ? 5000 : max_nodes);

  struct TreeRow {
    int node_id;
    int parent_id;
    int depth;
    winrpa::CachedNodeData data;
  };
  struct TreeRes {
    bool ok = false;
    std::string error;
    std::vector<TreeRow> rows;
  };

  auto res = winrpa::MtaComWorker::instance().submit([&](IUIAutomation* uia) -> TreeRes {
    TreeRes out;
    try {
      winrpa::ComPtr<IUIAutomationElement> root;
      if (el_raw != nullptr) {
        el_raw->AddRef();
        root.reset(el_raw);
      } else {
        if (FAILED(uia->GetRootElement(root.put())) || !root) {
          out.error = "Failed to get UIA root element.";
          return out;
        }
      }
      auto cache_req = winrpa::make_standard_cache_request(uia, false);
      winrpa::ComPtr<IUIAutomationTreeWalker> walker;
      if (FAILED(uia->get_ControlViewWalker(walker.put())) || !walker) {
        out.error = "Failed to acquire UIA ControlViewWalker.";
        return out;
      }
      winrpa::ComPtr<IUIAutomationElement> cached_root;
      if (FAILED(root->BuildUpdatedCache(cache_req.get(), cached_root.put())) ||
          !cached_root) {
        out.error = "Failed to cache root element for UI tree snapshot.";
        return out;
      }

      auto walk = [&](auto& self, IUIAutomationElement* node, int parent_id, int depth) -> void {
        if (static_cast<int>(out.rows.size()) >= nodes_cap) {
          return;
        }
        const int my_id = static_cast<int>(out.rows.size()) + 1;
        out.rows.push_back({my_id, parent_id, depth, winrpa::read_cached_node(node, false)});
        if (depth >= depth_cap || static_cast<int>(out.rows.size()) >= nodes_cap) {
          return;
        }
        winrpa::ComPtr<IUIAutomationElement> child;
        if (FAILED(walker->GetFirstChildElementBuildCache(
                node, cache_req.get(), child.put()))) {
          return;
        }
        while (child && static_cast<int>(out.rows.size()) < nodes_cap) {
          self(self, child.get(), my_id, depth + 1);
          winrpa::ComPtr<IUIAutomationElement> next;
          if (FAILED(walker->GetNextSiblingElementBuildCache(
                  child.get(), cache_req.get(), next.put()))) {
            break;
          }
          child = std::move(next);
        }
      };

      walk(walk, cached_root.get(), 0, 0);
      out.ok = true;
    } catch (const std::exception& e) {
      out.error = e.what();
    }
    return out;
  });

  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }

  const R_xlen_t n = static_cast<R_xlen_t>(res.rows.size());
  cpp11::writable::integers node_id(n);
  cpp11::writable::integers parent_id(n);
  cpp11::writable::integers depth(n);
  cpp11::writable::strings name(n);
  cpp11::writable::strings automation_id(n);
  cpp11::writable::strings control_type(n);
  cpp11::writable::strings class_name(n);
  cpp11::writable::logicals enabled(n);
  cpp11::writable::integers left(n);
  cpp11::writable::integers top(n);
  cpp11::writable::integers right(n);
  cpp11::writable::integers bottom(n);

  for (R_xlen_t i = 0; i < n; ++i) {
    const auto& r = res.rows[static_cast<std::size_t>(i)];
    node_id[i] = r.node_id;
    parent_id[i] = r.parent_id;
    depth[i] = r.depth;
    name[i] = r.data.name;
    automation_id[i] = r.data.automation_id;
    control_type[i] = r.data.control_type;
    class_name[i] = r.data.class_name;
    enabled[i] = r.data.enabled;
    left[i] = r.data.left;
    top[i] = r.data.top;
    right[i] = r.data.right;
    bottom[i] = r.data.bottom;
  }

  using namespace cpp11::literals;
  return cpp11::writable::data_frame({
      "node_id"_nm = node_id,
      "parent_id"_nm = parent_id,
      "depth"_nm = depth,
      "name"_nm = name,
      "automation_id"_nm = automation_id,
      "control_type"_nm = control_type,
      "class_name"_nm = class_name,
      "enabled"_nm = enabled,
      "left"_nm = left,
      "top"_nm = top,
      "right"_nm = right,
      "bottom"_nm = bottom
  });
#else
  (void)elem_xptr;
  (void)max_depth;
  (void)max_nodes;
  winrpa::require_windows_or_stop("cpp_uia_snapshot_tree()");
  return cpp11::writable::data_frame(static_cast<SEXP>(cpp11::writable::list()));
#endif
}

[[cpp11::register]]
void cpp_uia_set_focus(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct OpRes { bool ok = false; std::string error; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation*) -> OpRes {
    HRESULT hr = el_raw->SetFocus();
    if (FAILED(hr)) {
      return {false, "SetFocus failed on UIA element."};
    }
    return {true, ""};
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_set_focus()");
#endif
}

// The top-level window that contains `elem` (walking up to the first ancestor
// with a native window handle), or NULL when there is none.
[[cpp11::register]]
SEXP cpp_uia_top_window(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto found = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation* uia) -> IUIAutomationElement* {
    winrpa::ComPtr<IUIAutomationTreeWalker> walker;
    if (FAILED(uia->get_ControlViewWalker(walker.put())) || !walker) {
      return nullptr;
    }
    el_raw->AddRef();
    winrpa::ComPtr<IUIAutomationElement> cur(el_raw);
    for (int depth = 0; depth < 64 && cur; ++depth) {
      HWND h = winrpa::get_element_hwnd(cur.get());
      if (h != nullptr) {
        HWND root = GetAncestor(h, GA_ROOT);
        winrpa::ComPtr<IUIAutomationElement> top;
        if (root != nullptr &&
            SUCCEEDED(uia->ElementFromHandle(reinterpret_cast<UIA_HWND>(root), top.put())) && top) {
          return top.detach();
        }
        return nullptr;
      }
      winrpa::ComPtr<IUIAutomationElement> parent;
      if (FAILED(walker->GetParentElement(cur.get(), parent.put()))) {
        break;
      }
      cur = std::move(parent);
    }
    return nullptr;
  });
  return winrpa::wrap_single_element(found);
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_top_window()");
  return R_NilValue;
#endif
}

[[cpp11::register]]
void cpp_uia_window_focus(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct OpRes { bool ok = false; std::string error; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation*) -> OpRes {
    winrpa::ComPtr<IUIAutomationWindowPattern> pat;
    if (SUCCEEDED(el_raw->GetCurrentPatternAs(
            UIA_WindowPatternId, IID_IUIAutomationWindowPattern,
            reinterpret_cast<void**>(pat.put()))) &&
        pat) {
      WindowVisualState vis = WindowVisualState_Normal;
      if (SUCCEEDED(pat->get_CurrentWindowVisualState(&vis)) &&
          vis == WindowVisualState_Minimized) {
        pat->SetWindowVisualState(WindowVisualState_Normal);
      }
    }

    bool hwnd_ok = false;
    HWND hwnd = winrpa::get_element_hwnd(el_raw);
    if (hwnd != nullptr) {
      if (IsIconic(hwnd)) {
        ShowWindow(hwnd, SW_RESTORE);
      }
      BringWindowToTop(hwnd);
      if (SetForegroundWindow(hwnd) != FALSE) {
        hwnd_ok = true;
      }
      HWND fg = GetForegroundWindow();
      if (fg != hwnd) {
        const DWORD my_tid = GetCurrentThreadId();
        const DWORD fg_tid = (fg != nullptr) ? GetWindowThreadProcessId(fg, nullptr) : 0UL;
        const bool attached = (fg_tid != 0UL && fg_tid != my_tid &&
                               AttachThreadInput(my_tid, fg_tid, TRUE) != FALSE);
        BringWindowToTop(hwnd);
        if (SetForegroundWindow(hwnd) != FALSE || GetForegroundWindow() == hwnd) {
          hwnd_ok = true;
        }
        if (attached) {
          AttachThreadInput(my_tid, fg_tid, FALSE);
        }
      } else {
        hwnd_ok = true;
      }
    }

    const HRESULT hr_focus = el_raw->SetFocus();
    if (!hwnd_ok && FAILED(hr_focus)) {
      return {false, "Failed to focus or bring target window/element to the foreground."};
    }
    return {true, ""};
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_window_focus()");
#endif
}

[[cpp11::register]]
void cpp_uia_window_state(SEXP elem_xptr, std::string action) {
  if (action != "maximize" && action != "minimize" &&
      action != "restore" && action != "close") {
    cpp11::stop("Unknown window state action: '%s'.", action.c_str());
  }
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct OpRes { bool ok = false; std::string error; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, &action](IUIAutomation*) -> OpRes {
    winrpa::ComPtr<IUIAutomationWindowPattern> pat;
    if (SUCCEEDED(el_raw->GetCurrentPatternAs(
            UIA_WindowPatternId, IID_IUIAutomationWindowPattern,
            reinterpret_cast<void**>(pat.put()))) &&
        pat) {
      HRESULT hr = E_FAIL;
      if (action == "maximize") {
        hr = pat->SetWindowVisualState(WindowVisualState_Maximized);
      } else if (action == "minimize") {
        hr = pat->SetWindowVisualState(WindowVisualState_Minimized);
      } else if (action == "restore") {
        hr = pat->SetWindowVisualState(WindowVisualState_Normal);
      } else if (action == "close") {
        hr = pat->Close();
      }
      if (SUCCEEDED(hr)) {
        return {true, ""};
      }
    }

    HWND hwnd = winrpa::get_element_hwnd(el_raw);
    if (hwnd != nullptr) {
      if (action == "maximize") {
        ShowWindow(hwnd, SW_MAXIMIZE);
        return {true, ""};
      }
      if (action == "minimize") {
        ShowWindow(hwnd, SW_MINIMIZE);
        return {true, ""};
      }
      if (action == "restore") {
        ShowWindow(hwnd, SW_RESTORE);
        return {true, ""};
      }
      if (action == "close") {
        if (PostMessageW(hwnd, WM_CLOSE, static_cast<WPARAM>(0), static_cast<LPARAM>(0)) != FALSE) {
          return {true, ""};
        }
      }
    }

    return {
        false,
        "Target element does not support UIA WindowPattern and exposes no active HWND."
    };
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
#else
  (void)elem_xptr;
  (void)action;
  winrpa::require_windows_or_stop("cpp_uia_window_state()");
#endif
}

[[cpp11::register]]
bool cpp_uia_invoke(SEXP elem_xptr, int timeout_ms) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto res = winrpa::run_pattern_action(el_raw, timeout_ms, [](IUIAutomationElement* el) {
    winrpa::PatternOpResult out;
    winrpa::ComPtr<IUIAutomationInvokePattern> pat;
    HRESULT hr = el->GetCurrentPatternAs(
        UIA_InvokePatternId, IID_IUIAutomationInvokePattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      out.error = "Element does not support UIA InvokePattern.";
      return out;
    }
    if (FAILED(pat->Invoke())) {
      out.error = "InvokePattern::Invoke() failed.";
      return out;
    }
    out.ok = true;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  return !res.pending;
#else
  (void)elem_xptr;
  (void)timeout_ms;
  winrpa::require_windows_or_stop("cpp_uia_invoke()");
  return false;
#endif
}

[[cpp11::register]]
std::string cpp_uia_get_value(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct ValRes { bool ok = false; std::string error; std::string value; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation*) -> ValRes {
    winrpa::ComPtr<IUIAutomationValuePattern> pat;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_ValuePatternId, IID_IUIAutomationValuePattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      return {false, "Element does not support UIA ValuePattern.", ""};
    }
    winrpa::BstrGuard bstr;
    hr = pat->get_CurrentValue(bstr.put());
    if (FAILED(hr)) {
      return {false, "ValuePattern::get_CurrentValue() failed.", ""};
    }
    return {true, "", winrpa::bstr_to_utf8(bstr.get())};
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  return res.value;
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_get_value()");
  return "";
#endif
}

// Whether the element says it is a password control (UIA IsPassword): 1 or 0, NA when the
// provider does not answer. Used by rpa_type(secret = TRUE) to pick SetValue or keystrokes.
[[cpp11::register]]
int cpp_uia_is_password(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto res = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation*) -> int {
    BOOL password = FALSE;
    if (FAILED(el_raw->get_CurrentIsPassword(&password))) return NA_LOGICAL;
    return password ? 1 : 0;
  });
  return res;
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_is_password()");
  return NA_LOGICAL;
#endif
}

// The process that owns an element, from UI Automation or, failing that, from its window. 0 when
// neither says.
[[cpp11::register]]
int cpp_uia_pid(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el = winrpa::unwrap_element_or_stop(elem_xptr);
  return winrpa::MtaComWorker::instance().submit([el](IUIAutomation*) -> int {
    int pid = 0;
    if (SUCCEEDED(el->get_CurrentProcessId(&pid)) && pid != 0) return pid;
    DWORD owner = 0;
    HWND hwnd = winrpa::get_element_hwnd(el);
    if (hwnd != nullptr) GetWindowThreadProcessId(hwnd, &owner);
    return static_cast<int>(owner);
  });
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_pid()");
  return 0;
#endif
}

// The text of an element's UIA TextPattern: the visible ranges (a terminal returns one per screen
// row), or the whole document as one range. Each range comes with its bounding rectangles in
// screen pixels, (left, top, width, height) per rectangle, so callers can map text to pixels.
[[cpp11::register]]
cpp11::list cpp_uia_text_read(SEXP elem_xptr, bool visible) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct TextRes {
    bool ok = false;
    std::string error;
    std::vector<std::string> text;
    std::vector<std::vector<double>> rects;
  };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, visible](IUIAutomation*) -> TextRes {
    TextRes out;
    winrpa::ComPtr<IUIAutomationTextPattern> pat;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_TextPatternId, IID_IUIAutomationTextPattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      out.error = "Element does not support UIA TextPattern.";
      return out;
    }
    auto take = [&out](IUIAutomationTextRange* r) {
      winrpa::BstrGuard bstr;
      std::string t;
      if (SUCCEEDED(r->GetText(-1, bstr.put())) && bstr.get()) t = winrpa::bstr_to_utf8(bstr.get());
      std::vector<double> rc;
      SAFEARRAY* sa = nullptr;
      if (SUCCEEDED(r->GetBoundingRectangles(&sa)) && sa) {
        double* d = nullptr;
        LONG lb = 0, ub = -1;
        SafeArrayGetLBound(sa, 1, &lb);
        SafeArrayGetUBound(sa, 1, &ub);
        if (ub >= lb && SUCCEEDED(SafeArrayAccessData(sa, reinterpret_cast<void**>(&d))) && d) {
          rc.assign(d, d + (ub - lb + 1));
          SafeArrayUnaccessData(sa);
        }
        SafeArrayDestroy(sa);
      }
      out.text.push_back(std::move(t));
      out.rects.push_back(std::move(rc));
    };
    if (visible) {
      winrpa::ComPtr<IUIAutomationTextRangeArray> arr;
      hr = pat->GetVisibleRanges(arr.put());
      if (FAILED(hr) || !arr) {
        out.error = "TextPattern::GetVisibleRanges() failed.";
        return out;
      }
      int n = 0;
      arr->get_Length(&n);
      for (int i = 0; i < n; ++i) {
        winrpa::ComPtr<IUIAutomationTextRange> r;
        if (SUCCEEDED(arr->GetElement(i, r.put())) && r) take(r.get());
      }
    } else {
      winrpa::ComPtr<IUIAutomationTextRange> r;
      hr = pat->get_DocumentRange(r.put());
      if (FAILED(hr) || !r) {
        out.error = "TextPattern::get_DocumentRange() failed.";
        return out;
      }
      take(r.get());
    }
    out.ok = true;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  cpp11::writable::strings text(static_cast<R_xlen_t>(res.text.size()));
  cpp11::writable::list rects(static_cast<R_xlen_t>(res.rects.size()));
  for (size_t i = 0; i < res.text.size(); ++i) {
    text[static_cast<R_xlen_t>(i)] = res.text[i];
    rects[static_cast<R_xlen_t>(i)] = cpp11::writable::doubles(res.rects[i].begin(), res.rects[i].end());
  }
  return cpp11::writable::list({cpp11::named_arg("text") = text, cpp11::named_arg("rects") = rects});
#else
  (void)elem_xptr;
  (void)visible;
  winrpa::require_windows_or_stop("cpp_uia_text_read()");
  return cpp11::writable::list();
#endif
}

// A custom UIA property that an app registers itself, such as Excel's CellFormula: the property is
// identified by a GUID, and the client registers the same GUID to learn the PROPERTYID the
// process assigned it. type: 0 string, 1 int, 2 bool. Returns list(supported, value); value is
// NULL when the element does not support the property (an empty VARIANT).
[[cpp11::register]]
cpp11::list cpp_uia_custom_property(SEXP elem_xptr, std::string guid, int type, std::string name) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct PropRes { bool ok = false; std::string error; int vt = VT_EMPTY; std::string s; int i = 0; bool b = false; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, guid, type, name](IUIAutomation*) -> PropRes {
    PropRes out;
    // Registering is idempotent per process: the same GUID always gets the same PROPERTYID.
    static std::mutex mu;
    static std::vector<std::pair<std::string, PROPERTYID>> ids;
    PROPERTYID pid = 0;
    {
      std::lock_guard<std::mutex> lock(mu);
      for (auto& p : ids) if (p.first == guid) pid = p.second;
    }
    if (pid == 0) {
      GUID g;
      std::wstring wg = winrpa::utf8_to_wide(guid);
      if (FAILED(CLSIDFromString(wg.c_str(), &g))) {
        out.error = "Not a GUID: " + guid;
        return out;
      }
      static const GUID clsid_registrar = {0x6e29fabf, 0x9977, 0x42d1, {0x8d, 0x0e, 0xca, 0x7e, 0x61, 0xad, 0x87, 0xe6}};
      static const GUID iid_registrar = {0x8609c4ec, 0x4a1a, 0x4d88, {0xa3, 0x57, 0x5a, 0x66, 0xe0, 0x60, 0xe1, 0xcf}};
      winrpa::ComPtr<IUIAutomationRegistrar> reg;
      if (FAILED(CoCreateInstance(clsid_registrar, nullptr, CLSCTX_INPROC_SERVER, iid_registrar,
                                  reinterpret_cast<void**>(reg.put()))) || !reg) {
        out.error = "Could not create the UIA registrar (CUIAutomationRegistrar).";
        return out;
      }
      std::wstring wname = winrpa::utf8_to_wide(name);
      UIAutomationPropertyInfo info;
      info.guid = g;
      info.pProgrammaticName = wname.c_str();
      info.type = type == 1 ? UIAutomationType_Int : type == 2 ? UIAutomationType_Bool : UIAutomationType_String;
      HRESULT hr = reg->RegisterProperty(&info, &pid);
      if (FAILED(hr) || pid == 0) {
        char buf[96];
        std::snprintf(buf, sizeof buf, "RegisterProperty failed (HRESULT 0x%08lX).", static_cast<unsigned long>(hr));
        out.error = buf;
        return out;
      }
      std::lock_guard<std::mutex> lock(mu);
      ids.emplace_back(guid, pid);
    }
    winrpa::VariantGuard v;
    HRESULT hr = el_raw->GetCurrentPropertyValue(pid, &v.v);
    if (FAILED(hr)) {
      out.error = "GetCurrentPropertyValue failed for " + name + ".";
      return out;
    }
    out.ok = true;
    out.vt = v.v.vt;
    if (v.v.vt == VT_BSTR) out.s = v.v.bstrVal ? winrpa::bstr_to_utf8(v.v.bstrVal) : "";
    else if (v.v.vt == VT_I4) out.i = v.v.lVal;
    else if (v.v.vt == VT_BOOL) out.b = v.v.boolVal != VARIANT_FALSE;
    else if (v.v.vt != VT_EMPTY) {
      // Some providers answer with a UIA "not supported" sentinel (VT_UNKNOWN) instead.
      out.vt = VT_EMPTY;
    }
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  SEXP value = R_NilValue;
  if (res.vt == VT_BSTR) value = cpp11::as_sexp(res.s);
  else if (res.vt == VT_I4) value = cpp11::as_sexp(res.i);
  else if (res.vt == VT_BOOL) value = cpp11::as_sexp(res.b);
  return cpp11::writable::list({cpp11::named_arg("supported") = cpp11::as_sexp(res.vt != VT_EMPTY),
                                cpp11::named_arg("value") = value});
#else
  (void)elem_xptr; (void)guid; (void)type; (void)name;
  winrpa::require_windows_or_stop("cpp_uia_custom_property()");
  return cpp11::writable::list();
#endif
}

// `unchanged` is TRUE, with the value still shown in `shows`, when SetValue succeeded and changed nothing,
// as a WinForms DateTimePicker does. A control
// may show a new value late, so it is read again for up to half a second. Password fields and
// controls whose value cannot be read are not checked.
[[cpp11::register]]
cpp11::writable::list cpp_uia_set_value(SEXP elem_xptr, std::string value) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  const std::wstring wide = winrpa::utf8_to_wide(value);
  struct OpRes { bool ok = false; std::string error; bool unchanged = false; std::string shows; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, &wide, &value](IUIAutomation*) -> OpRes {
    winrpa::ComPtr<IUIAutomationValuePattern> pat;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_ValuePatternId, IID_IUIAutomationValuePattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      return {false, "Element does not support UIA ValuePattern."};
    }
    BOOL password = FALSE;
    winrpa::BstrGuard before;
    const bool check = SUCCEEDED(el_raw->get_CurrentIsPassword(&password)) && !password &&
                       SUCCEEDED(pat->get_CurrentValue(before.put())) &&
                       winrpa::bstr_to_utf8(before.get()) != value;
    BSTR b = SysAllocString(wide.c_str());
    if (b == nullptr) {
      return {false, "SysAllocString allocation failed."};
    }
    hr = pat->SetValue(b);
    SysFreeString(b);
    if (FAILED(hr)) {
      return {false, "ValuePattern::SetValue() failed."};
    }
    OpRes out;
    out.ok = true;
    if (!check) return out;
    const std::string old = winrpa::bstr_to_utf8(before.get());
    for (int i = 0; i < 20; ++i) {
      winrpa::BstrGuard now;
      if (FAILED(pat->get_CurrentValue(now.put())) || winrpa::bstr_to_utf8(now.get()) != old) return out;
      std::this_thread::sleep_for(std::chrono::milliseconds(25));
    }
    out.unchanged = true;
    out.shows = old;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  using namespace cpp11::literals;
  return cpp11::writable::list({"unchanged"_nm = res.unchanged, "shows"_nm = res.shows});
#else
  (void)elem_xptr;
  (void)value;
  winrpa::require_windows_or_stop("cpp_uia_set_value()");
  return cpp11::writable::list();
#endif
}

[[cpp11::register]]
std::string cpp_uia_toggle(SEXP elem_xptr, int timeout_ms) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto res = winrpa::run_pattern_action(el_raw, timeout_ms, [](IUIAutomationElement* el) {
    winrpa::PatternOpResult out;
    winrpa::ComPtr<IUIAutomationTogglePattern> pat;
    HRESULT hr = el->GetCurrentPatternAs(
        UIA_TogglePatternId, IID_IUIAutomationTogglePattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      out.error = "Element does not support UIA TogglePattern.";
      return out;
    }
    if (FAILED(pat->Toggle())) {
      out.error = "TogglePattern::Toggle() failed.";
      return out;
    }
    ToggleState st = ToggleState_Indeterminate;
    pat->get_CurrentToggleState(&st);
    out.value = "indeterminate";
    if (st == ToggleState_Off) out.value = "off";
    else if (st == ToggleState_On) out.value = "on";
    out.ok = true;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  return res.pending ? std::string("pending") : res.value;
#else
  (void)elem_xptr;
  (void)timeout_ms;
  winrpa::require_windows_or_stop("cpp_uia_toggle()");
  return "";
#endif
}

// ScrollPattern: set the scroll position in percent (a negative value leaves that axis as it is),
// then read it back. Returns c(horizontal, vertical, horizontal_view, vertical_view,
// horizontally_scrollable, vertically_scrollable); positions are -1 on an axis that cannot scroll.
[[cpp11::register]]
cpp11::doubles cpp_uia_scroll_percent(SEXP elem_xptr, double horizontal, double vertical, int timeout_ms) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto res = winrpa::run_pattern_action(el_raw, timeout_ms, [horizontal, vertical](IUIAutomationElement* el) {
    winrpa::PatternOpResult out;
    winrpa::ComPtr<IUIAutomationScrollPattern> pat;
    HRESULT hr = el->GetCurrentPatternAs(UIA_ScrollPatternId, IID_IUIAutomationScrollPattern,
                                         reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      out.error = "Element does not support UIA ScrollPattern.";
      return out;
    }
    if (horizontal >= 0 || vertical >= 0) {
      double h = horizontal >= 0 ? (horizontal > 100 ? 100 : horizontal) : -1.0;  // UIA_ScrollPatternNoScroll
      double v = vertical >= 0 ? (vertical > 100 ? 100 : vertical) : -1.0;  // UIA_ScrollPatternNoScroll
      if (FAILED(pat->SetScrollPercent(h, v))) {
        out.error = "ScrollPattern::SetScrollPercent() failed.";
        return out;
      }
    }
    double hp = -1, vp = -1, hv = 0, vv = 0;
    BOOL hs = FALSE, vs = FALSE;
    pat->get_CurrentHorizontalScrollPercent(&hp);
    pat->get_CurrentVerticalScrollPercent(&vp);
    pat->get_CurrentHorizontalViewSize(&hv);
    pat->get_CurrentVerticalViewSize(&vv);
    pat->get_CurrentHorizontallyScrollable(&hs);
    pat->get_CurrentVerticallyScrollable(&vs);
    char buf[200];
    std::snprintf(buf, sizeof(buf), "%.17g %.17g %.17g %.17g %d %d", hp, vp, hv, vv, hs ? 1 : 0, vs ? 1 : 0);
    out.value = buf;
    out.ok = true;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  cpp11::writable::doubles r(6);
  for (int i = 0; i < 6; ++i) r[i] = NA_REAL;
  if (!res.pending) {
    double v[6];
    if (std::sscanf(res.value.c_str(), "%lf %lf %lf %lf %lf %lf", &v[0], &v[1], &v[2], &v[3], &v[4], &v[5]) == 6) {
      for (int i = 0; i < 6; ++i) r[i] = v[i];
    }
  }
  return r;
#else
  (void)elem_xptr;
  (void)horizontal;
  (void)vertical;
  (void)timeout_ms;
  winrpa::require_windows_or_stop("cpp_uia_scroll_percent()");
  return cpp11::writable::doubles();
#endif
}

[[cpp11::register]]
bool cpp_uia_select(SEXP elem_xptr, int timeout_ms) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto res = winrpa::run_pattern_action(el_raw, timeout_ms, [](IUIAutomationElement* el) {
    winrpa::PatternOpResult out;
    winrpa::ComPtr<IUIAutomationSelectionItemPattern> pat;
    HRESULT hr = el->GetCurrentPatternAs(
        UIA_SelectionItemPatternId, IID_IUIAutomationSelectionItemPattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      out.error = "Element does not support UIA SelectionItemPattern.";
      return out;
    }
    if (FAILED(pat->Select())) {
      out.error = "SelectionItemPattern::Select() failed.";
      return out;
    }
    out.ok = true;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  return !res.pending;
#else
  (void)elem_xptr;
  (void)timeout_ms;
  winrpa::require_windows_or_stop("cpp_uia_select()");
  return false;
#endif
}

[[cpp11::register]]
bool cpp_uia_expand_collapse(SEXP elem_xptr, bool expand, int timeout_ms) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  auto res = winrpa::run_pattern_action(el_raw, timeout_ms, [expand](IUIAutomationElement* el) {
    winrpa::PatternOpResult out;
    winrpa::ComPtr<IUIAutomationExpandCollapsePattern> pat;
    HRESULT hr = el->GetCurrentPatternAs(
        UIA_ExpandCollapsePatternId, IID_IUIAutomationExpandCollapsePattern,
        reinterpret_cast<void**>(pat.put()));
    if (FAILED(hr) || !pat) {
      out.error = "Element does not support UIA ExpandCollapsePattern.";
      return out;
    }
    if (FAILED(expand ? pat->Expand() : pat->Collapse())) {
      out.error = expand ? "Expand() failed." : "Collapse() failed.";
      return out;
    }
    out.ok = true;
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  return !res.pending;
#else
  (void)elem_xptr;
  (void)expand;
  (void)timeout_ms;
  winrpa::require_windows_or_stop("cpp_uia_expand_collapse()");
  return false;
#endif
}

// Returns how the element was scrolled: "scroll_item" (ScrollItemPattern) or "legacy_select"
// (MSAA accSelect with TAKEFOCUS | TAKESELECTION through LegacyIAccessiblePattern, used when the
// element has no ScrollItemPattern and `fallback` is true). MSAA-backed items such as WinForms
// DataGridView cells make themselves current on accSelect, which scrolls them into view, but it
// also moves focus and selection to them.
[[cpp11::register]]
std::string cpp_uia_scroll_into_view(SEXP elem_xptr, bool fallback) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct OpRes { bool ok = false; std::string out; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, fallback](IUIAutomation*) -> OpRes {
    winrpa::ComPtr<IUIAutomationScrollItemPattern> pat;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_ScrollItemPatternId, IID_IUIAutomationScrollItemPattern,
        reinterpret_cast<void**>(pat.put()));
    if (SUCCEEDED(hr) && pat) {
      hr = pat->ScrollIntoView();
      if (FAILED(hr)) return {false, "ScrollItemPattern::ScrollIntoView() failed."};
      return {true, "scroll_item"};
    }
    if (!fallback) return {false, "Element does not support UIA ScrollItemPattern."};
    winrpa::ComPtr<IUIAutomationLegacyIAccessiblePattern> leg;
    hr = el_raw->GetCurrentPatternAs(
        UIA_LegacyIAccessiblePatternId, IID_IUIAutomationLegacyIAccessiblePattern,
        reinterpret_cast<void**>(leg.put()));
    if (FAILED(hr) || !leg) {
      return {false, "Element supports neither UIA ScrollItemPattern nor LegacyIAccessiblePattern."};
    }
    hr = leg->Select(SELFLAG_TAKEFOCUS | SELFLAG_TAKESELECTION);
    if (FAILED(hr)) {
      return {false, "Element has no ScrollItemPattern and LegacyIAccessible Select() failed."};
    }
    return {true, "legacy_select"};
  });
  if (!res.ok) cpp11::stop("%s", res.out.c_str());
  return res.out;
#else
  (void)elem_xptr; (void)fallback;
  winrpa::require_windows_or_stop("cpp_uia_scroll_into_view()");
  return "";
#endif
}

#ifdef _WIN32
namespace winrpa {
// A WinForms DataGridView on .NET Framework, read through MSAA instead of UIA.
//
// Its UIA provider cannot be asked for a cell: one GridPattern::GetItem returns no cell and the
// application then dies of a StackOverflowException, whatever the number of rows. Its MSAA
// object is sound and is indexed (child n is row n), so any row is one call away.
// Cells come back to UIA through ElementFromIAccessible: they have a Value, a rectangle and the
// LegacyIAccessible pattern that rpa_scroll_into_view() uses. .NET (Core) grids answer GetItem
// correctly (their provider description names coreclr.dll), so rpa_grid_cell() leaves them to
// UIA; rpa_read_table() reads every WinForms grid here, since walking the UIA rows of a
// 1,000-row .NET 10 grid took over 6 minutes.
struct MsaaGrid {
  ComPtr<IAccessible> acc;
  bool has_top = false;    // child 1 is the column header row
  bool has_side = false;   // child 1 of every row is its row header
  int rows = 0;
  int cols = 0;

  static long role(IAccessible* a) {
    VARIANT self; VariantInit(&self); self.vt = VT_I4; self.lVal = CHILDID_SELF;
    VARIANT r; VariantInit(&r);
    long out = 0;
    if (SUCCEEDED(a->get_accRole(self, &r)) && r.vt == VT_I4) out = r.lVal;
    VariantClear(&r);
    return out;
  }
  static bool child(IAccessible* a, long index, ComPtr<IAccessible>& out) {
    VARIANT i; VariantInit(&i); i.vt = VT_I4; i.lVal = index;
    ComPtr<IDispatch> d;
    return SUCCEEDED(a->get_accChild(i, d.put())) && d &&
           SUCCEEDED(d->QueryInterface(IID_IAccessible, reinterpret_cast<void**>(out.put()))) && out;
  }
  static std::string text(IAccessible* a, bool name) {
    VARIANT self; VariantInit(&self); self.vt = VT_I4; self.lVal = CHILDID_SELF;
    BstrGuard b;
    const HRESULT hr = name ? a->get_accName(self, b.put()) : a->get_accValue(self, b.put());
    return SUCCEEDED(hr) ? bstr_to_utf8(b.get()) : std::string();
  }

  // True when `el` is such a grid with at least one row; fills in rows and cols. Grids of older
  // applications have no GridPattern at all, so the counts come from MSAA too.
  // With framework_only, .NET (Core) grids are refused: GetItem works there.
  bool open(IUIAutomationElement* el, bool framework_only = true) {
    BstrGuard fw, desc;
    if (FAILED(el->get_CurrentFrameworkId(fw.put())) || bstr_to_utf8(fw.get()) != "WinForm") return false;
    if (framework_only && SUCCEEDED(el->get_CurrentProviderDescription(desc.put())) &&
        bstr_to_utf8(desc.get()).find("coreclr.dll") != std::string::npos) return false;
    UIA_HWND hwnd = nullptr;
    if (FAILED(el->get_CurrentNativeWindowHandle(&hwnd)) || hwnd == nullptr) return false;
    if (FAILED(AccessibleObjectFromWindow(reinterpret_cast<HWND>(hwnd), static_cast<DWORD>(OBJID_CLIENT),
                                          IID_IAccessible, reinterpret_cast<void**>(acc.put()))) || !acc) return false;
    if (role(acc.get()) != ROLE_SYSTEM_TABLE) return false;
    long n = 0;
    if (FAILED(acc->get_accChildCount(&n))) return false;
    // After the rows come up to two scroll bars.
    for (int i = 0; i < 2 && n > 0; ++i) {
      ComPtr<IAccessible> last;
      if (child(acc.get(), n, last) && role(last.get()) == ROLE_SYSTEM_ROW) break;
      n--;
    }
    ComPtr<IAccessible> top, head;
    if (n < 1 || !child(acc.get(), 1, top) || role(top.get()) != ROLE_SYSTEM_ROW || !child(top.get(), 1, head)) return false;
    const long h = role(head.get());
    has_top = h != ROLE_SYSTEM_ROWHEADER && h != ROLE_SYSTEM_CELL;
    rows = static_cast<int>(n) - (has_top ? 1 : 0);
    ComPtr<IAccessible> first, side;
    long kids = 0;
    if (rows < 1 || !row(0, first) || FAILED(first->get_accChildCount(&kids)) || !child(first.get(), 1, side)) return false;
    has_side = role(side.get()) == ROLE_SYSTEM_ROWHEADER;
    cols = static_cast<int>(kids) - (has_side ? 1 : 0);
    ComPtr<IAccessible> c;
    return cols > 0 && cell(0, 0, c) && role(c.get()) == ROLE_SYSTEM_CELL;
  }
  bool row(int r, ComPtr<IAccessible>& out) const {
    return child(acc.get(), static_cast<long>(r) + 1 + (has_top ? 1 : 0), out);
  }
  bool cell(int r, int c, ComPtr<IAccessible>& out) const {
    ComPtr<IAccessible> rw;
    return row(r, rw) && child(rw.get(), static_cast<long>(c) + 1 + (has_side ? 1 : 0), out);
  }
  // Header texts in the order shown; UIA lists them in the order the columns were made.
  bool headers(std::vector<std::string>& out) const {
    ComPtr<IAccessible> top;
    if (!has_top || !child(acc.get(), 1, top)) return false;
    std::vector<std::string> h;
    for (int c = 0; c < cols; ++c) {
      ComPtr<IAccessible> ce;
      if (!child(top.get(), static_cast<long>(c) + 1 + (has_side ? 1 : 0), ce)) return false;
      h.push_back(text(ce.get(), true));
    }
    out = std::move(h);
    return true;
  }
  // The values of one row. A row's own value is its cells' values joined with ';', one call for
  // the row; a value that itself holds a ';' makes the count wrong, and the cells are read singly.
  bool row_values(int r, std::vector<std::string>& out, int& single) const {
    out.clear();
    ComPtr<IAccessible> rw;
    if (!row(r, rw)) return false;
    const std::string v = text(rw.get(), false);
    if (cols > 1 && std::count(v.begin(), v.end(), ';') == cols - 1) {
      std::size_t from = 0;
      for (int c = 0; c < cols; ++c) {
        const std::size_t to = c == cols - 1 ? v.size() : v.find(';', from);
        out.push_back(v.substr(from, to - from));
        from = to + 1;
      }
      return true;
    }
    for (int c = 0; c < cols; ++c) {
      ComPtr<IAccessible> ce;
      if (!child(rw.get(), static_cast<long>(c) + 1 + (has_side ? 1 : 0), ce)) return false;
      out.push_back(text(ce.get(), false));
      single++;
    }
    return true;
  }
};
}  // namespace winrpa
#endif

// Reads a GridPattern element into nrow x ncol strings. rows_from/rows_to are 0-based, half-open
// (-1 = to the end). On a virtualizing grid (WPF DataGrid, WinUI ListView, ...) most rows have no
// UIA element until they are scrolled into view, and a walk of the tree sees only the visible
// slice. So this reads page by page: GridPattern::GetItem(r, 0) realises row r (WPF scrolls to it),
// then one FindAllBuildCache over the grid fetches every realised cell with its GridItem row,
// column, Name and Value in a single cross-process call. Rows the batch could not place are read
// cell by cell with GetItem; a row that still has no cell is an error, never a silent gap.
// The grid's scroll position is put back afterwards. A WinForms DataGridView is read row by row
// through MSAA instead (see MsaaGrid).
[[cpp11::register]]
cpp11::writable::list cpp_uia_read_table(SEXP elem_xptr, int rows_from, int rows_to) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);

  struct TableRes {
    bool ok = false;
    std::string error;
    int nrow = 0;      // rows in the grid
    int ncol = 0;
    int first = 0;     // first row read (0-based)
    int count = 0;     // rows read
    int pages = 0;     // batched FindAll calls
    int single = 0;    // cells read one by one
    int ms_getitem = 0;
    int ms_batch = 0;
    std::string via = "uia";
    std::vector<std::string> headers;
    std::vector<std::string> cells;
  };

  auto res = winrpa::MtaComWorker::instance().submit([el_raw, rows_from, rows_to](IUIAutomation* uia) -> TableRes {
    TableRes out;
    // A grid with every row realised (WPF without virtualization) can take longer than UIA's
    // 20 s transaction timeout to answer one batched walk of all its rows: WPF finds each next
    // row by listing all of them, so the walk grows with the square of the row count. Allow
    // 2 minutes while this read runs, then put the old timeout back. A walk that still times out
    // turns batching off and the rest is read cell by cell.
    struct TimeoutGuard {
      winrpa::ComPtr<IUIAutomation2> u2;
      DWORD old = 0;
      explicit TimeoutGuard(IUIAutomation* u) {
        if (SUCCEEDED(u->QueryInterface(IID_IUIAutomation2, reinterpret_cast<void**>(u2.put()))) && u2 &&
            SUCCEEDED(u2->get_TransactionTimeout(&old)) && old < 120000) {
          u2->put_TransactionTimeout(120000);
        } else {
          u2.reset();
        }
      }
      ~TimeoutGuard() { if (u2) u2->put_TransactionTimeout(old); }
    } timeout_guard(uia);
    winrpa::MsaaGrid msaa;
    if (msaa.open(el_raw, false)) {
      out.via = "msaa";
      msaa.headers(out.headers);
      out.nrow = msaa.rows;
      out.ncol = msaa.cols;
      out.first = std::min(rows_from < 0 ? 0 : rows_from, msaa.rows);
      const int last = (rows_to < 0 || rows_to > msaa.rows) ? msaa.rows : rows_to;
      out.count = std::max(0, last - out.first);
      const auto t0 = std::chrono::steady_clock::now();
      out.cells.reserve(static_cast<std::size_t>(out.count) * static_cast<std::size_t>(msaa.cols));
      std::vector<std::string> vals;
      for (int r = out.first; r < out.first + out.count; ++r) {
        if (winrpa::g_abort_requested.load(std::memory_order_acquire)) {
          out.error = "rpa_read_table() stopped by the kill-switch.";
          return out;
        }
        if (!msaa.row_values(r, vals, out.single)) {
          out.error = "The grid returned no row " + std::to_string(r + 1) + " of " + std::to_string(msaa.rows) +
                      " through MSAA; the table was not read.";
          return out;
        }
        for (auto& v : vals) out.cells.push_back(std::move(v));
      }
      out.ms_batch = static_cast<int>(std::chrono::duration_cast<std::chrono::milliseconds>(
          std::chrono::steady_clock::now() - t0).count());
      out.ok = true;
      return out;
    }

    winrpa::ComPtr<IUIAutomationGridPattern> grid;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_GridPatternId, IID_IUIAutomationGridPattern,
        reinterpret_cast<void**>(grid.put()));
    if (FAILED(hr) || !grid) {
      out.error = "Element does not support UIA GridPattern.";
      return out;
    }

    int rows = 0;
    int cols = 0;
    grid->get_CurrentRowCount(&rows);
    grid->get_CurrentColumnCount(&cols);
    out.nrow = rows;
    out.ncol = cols;

    auto header_names = [&](IUIAutomationElementArray* arr, std::vector<std::string>& dst) {
      int hlen = 0;
      arr->get_Length(&hlen);
      for (int c = 0; c < hlen; ++c) {
        winrpa::ComPtr<IUIAutomationElement> hel;
        winrpa::BstrGuard b;
        if (SUCCEEDED(arr->GetElement(c, hel.put())) && hel) hel->get_CurrentName(b.put());
        dst.push_back(winrpa::bstr_to_utf8(b.get()));
      }
    };
    winrpa::ComPtr<IUIAutomationTablePattern> tbl;
    if (SUCCEEDED(el_raw->GetCurrentPatternAs(
            UIA_TablePatternId, IID_IUIAutomationTablePattern,
            reinterpret_cast<void**>(tbl.put()))) &&
        tbl) {
      winrpa::ComPtr<IUIAutomationElementArray> hdr_arr;
      if (SUCCEEDED(tbl->GetCurrentColumnHeaders(hdr_arr.put())) && hdr_arr) header_names(hdr_arr.get(), out.headers);
    }
    if (out.headers.empty() && cols > 0) {
      // WPF's DataGrid answers TablePattern with no headers; its HeaderItem children are there.
      winrpa::ComPtr<IUIAutomationCondition> hc;
      VARIANT v; VariantInit(&v); v.vt = VT_I4; v.lVal = UIA_HeaderItemControlTypeId;
      if (SUCCEEDED(uia->CreatePropertyCondition(UIA_ControlTypePropertyId, v, hc.put())) && hc) {
        winrpa::ComPtr<IUIAutomationElementArray> arr;
        if (SUCCEEDED(el_raw->FindAll(TreeScope_Descendants, hc.get(), arr.put())) && arr) {
          int n = 0;
          arr->get_Length(&n);
          if (n == cols) header_names(arr.get(), out.headers);
        }
      }
    }

    int r0 = rows_from < 0 ? 0 : rows_from;
    int r1 = (rows_to < 0 || rows_to > rows) ? rows : rows_to;
    if (r0 > r1) r0 = r1;
    out.first = r0;
    out.count = r1 - r0;
    if (out.count <= 0 || cols <= 0) {
      out.ok = true;
      return out;
    }

    // Where the grid is scrolled now, to put it back.
    winrpa::ComPtr<IUIAutomationScrollPattern> scroll;
    double hpos = -1.0, vpos = -1.0;  // UIA_ScrollPatternNoScroll
    if (SUCCEEDED(el_raw->GetCurrentPatternAs(UIA_ScrollPatternId, IID_IUIAutomationScrollPattern,
                                              reinterpret_cast<void**>(scroll.put()))) && scroll) {
      scroll->get_CurrentHorizontalScrollPercent(&hpos);
      scroll->get_CurrentVerticalScrollPercent(&vpos);
    }

    const std::size_t ncells = static_cast<std::size_t>(out.count) * static_cast<std::size_t>(cols);
    out.cells.assign(ncells, std::string());
    std::vector<unsigned char> have(ncells, 0);
    std::vector<int> per_row(static_cast<std::size_t>(out.count), 0);

    winrpa::ComPtr<IUIAutomationCacheRequest> req;
    winrpa::ComPtr<IUIAutomationCondition> cond;
    bool batch = SUCCEEDED(uia->CreateCacheRequest(req.put())) && req;
    if (batch) {
      req->AddProperty(UIA_NamePropertyId);
      req->AddProperty(UIA_GridItemRowPropertyId);
      req->AddProperty(UIA_GridItemColumnPropertyId);
      req->AddProperty(UIA_ValueValuePropertyId);
      req->AddProperty(UIA_ControlTypePropertyId);
      req->AddProperty(UIA_BoundingRectanglePropertyId);
      req->AddProperty(UIA_IsGridItemPatternAvailablePropertyId);
      VARIANT t; VariantInit(&t); t.vt = VT_BOOL; t.boolVal = VARIANT_TRUE;
      batch = SUCCEEDED(uia->CreatePropertyCondition(UIA_IsGridItemPatternAvailablePropertyId, t, cond.put())) && cond;
    }

    auto put = [&](int r, int c, std::string text) {
      if (r < r0 || r >= r1 || c < 0 || c >= cols) return;
      std::size_t k = static_cast<std::size_t>(r - r0) * cols + c;
      // Later batches see the same cells again; a container being recycled can report a row it
      // no longer shows with an empty value. Keep the first non-empty text.
      if (!have[k]) { have[k] = 1; per_row[static_cast<std::size_t>(r - r0)]++; }
      else if (!out.cells[k].empty()) return;
      out.cells[k] = std::move(text);
    };
    auto cell_text = [](IUIAutomationElement* cell) {
      std::string text;
      winrpa::ComPtr<IUIAutomationValuePattern> vp;
      if (SUCCEEDED(cell->GetCurrentPatternAs(UIA_ValuePatternId, IID_IUIAutomationValuePattern,
                                              reinterpret_cast<void**>(vp.put()))) && vp) {
        winrpa::BstrGuard b;
        if (SUCCEEDED(vp->get_CurrentValue(b.put()))) text = winrpa::bstr_to_utf8(b.get());
      }
      if (text.empty()) {
        winrpa::BstrGuard b;
        if (SUCCEEDED(cell->get_CurrentName(b.put()))) text = winrpa::bstr_to_utf8(b.get());
      }
      return text;
    };
    // One cached element: if it is a grid cell, store it and return true.
    // Rows, groups and column headers are not cells, even where they report a GridItem position
    // (a WPF DataGrid row does: its row, column 0, its name as text). A cell with an empty
    // rectangle and no value belongs to a container being recycled: WPF names it
    // "Item: <other item>, Column Display Index: 0" for a moment. Neither is stored.
    // An element without the GridItem pattern still answers GridItemRow/Column with the
    // default, 0: a column header's text and resize grips would all land on row 1, column 1.
    auto take = [&](IUIAutomationElement* e) -> bool {
      winrpa::VariantGuard vr, vc, vv, vt, vb, vg;
      if (FAILED(e->GetCachedPropertyValue(UIA_IsGridItemPatternAvailablePropertyId, &vg.v)) ||
          vg.v.vt != VT_BOOL || vg.v.boolVal != VARIANT_TRUE) return false;
      if (SUCCEEDED(e->GetCachedPropertyValue(UIA_ControlTypePropertyId, &vt.v)) && vt.v.vt == VT_I4 &&
          (vt.v.lVal == UIA_DataItemControlTypeId || vt.v.lVal == UIA_GroupControlTypeId ||
           vt.v.lVal == UIA_ListItemControlTypeId || vt.v.lVal == UIA_TreeItemControlTypeId ||
           vt.v.lVal == UIA_HeaderControlTypeId || vt.v.lVal == UIA_HeaderItemControlTypeId)) return false;
      if (FAILED(e->GetCachedPropertyValue(UIA_GridItemRowPropertyId, &vr.v)) || vr.v.vt != VT_I4) return false;
      if (FAILED(e->GetCachedPropertyValue(UIA_GridItemColumnPropertyId, &vc.v)) || vc.v.vt != VT_I4) return false;
      std::string text;
      if (SUCCEEDED(e->GetCachedPropertyValue(UIA_ValueValuePropertyId, &vv.v)) && vv.v.vt == VT_BSTR)
        text = winrpa::bstr_to_utf8(vv.v.bstrVal);
      if (text.empty()) {
        bool empty_rect = false;
        if (SUCCEEDED(e->GetCachedPropertyValue(UIA_BoundingRectanglePropertyId, &vb.v)) &&
            vb.v.vt == (VT_R8 | VT_ARRAY) && vb.v.parray) {
          double* d = nullptr;
          if (SUCCEEDED(SafeArrayAccessData(vb.v.parray, reinterpret_cast<void**>(&d))) && d) {
            LONG ub = -1;
            SafeArrayGetUBound(vb.v.parray, 1, &ub);
            empty_rect = ub < 3 || d[2] <= 0.0 || d[3] <= 0.0;
            SafeArrayUnaccessData(vb.v.parray);
          }
        }
        if (empty_rect) return true;   // handled: a recycled placeholder, read again later
      }
      if (text.empty()) {
        winrpa::BstrGuard b;
        if (SUCCEEDED(e->get_CachedName(b.put()))) text = winrpa::bstr_to_utf8(b.get());
      }
      put(vr.v.lVal, vc.v.lVal, std::move(text));
      return true;
    };
    // Children of `parent`, each with its own children, in one call (cache scope
    // Element|Children). Rows are children of the grid and cells children of the rows, so this
    // never walks into the cells' own text elements, which a descendants search does. Group
    // items (a grouped WPF DataGrid) hold the rows one level further down: descend into those.
    winrpa::ComPtr<IUIAutomationCondition> all_cond;
    uia->CreateTrueCondition(all_cond.put());
    if (batch) batch = SUCCEEDED(req->put_TreeScope(static_cast<TreeScope>(TreeScope_Element | TreeScope_Children))) && all_cond;
    std::function<int(IUIAutomationElement*, int)> walk = [&](IUIAutomationElement* parent, int depth) -> int {
      winrpa::ComPtr<IUIAutomationElementArray> kids;
      const HRESULT hr_walk = parent->FindAllBuildCache(TreeScope_Children, all_cond.get(), req.get(), kids.put());
      if (FAILED(hr_walk) || !kids) {
        // A walk of the whole grid that timed out will time out again on every page: read the
        // remaining cells one by one instead.
        if (depth == 0 && hr_walk == static_cast<HRESULT>(0x80131505L)) batch = false;
        return 0;
      }
      out.pages++;
      int n = 0, placed = 0;
      kids->get_Length(&n);
      for (int i = 0; i < n; ++i) {
        winrpa::ComPtr<IUIAutomationElement> kid;
        if (FAILED(kids->GetElement(i, kid.put())) || !kid) continue;
        // Cells below an element win over the element itself: a WPF DataGrid row reports a
        // GridItem position too (its row, column 0), with the row's name as its text.
        winrpa::ComPtr<IUIAutomationElementArray> gk;
        int m = 0, here = 0;
        if (SUCCEEDED(kid->GetCachedChildren(gk.put())) && gk) {
          gk->get_Length(&m);
          for (int j = 0; j < m; ++j) {
            winrpa::ComPtr<IUIAutomationElement> g;
            if (SUCCEEDED(gk->GetElement(j, g.put())) && g && take(g.get())) here++;
          }
        }
        if (here > 0) { placed += here; continue; }
        if (take(kid.get())) { placed++; continue; }
        if (m > 0 && depth < 3) {
          // Column headers and scroll bars hold no cells.
          winrpa::VariantGuard ct;
          bool skip = SUCCEEDED(kid->GetCachedPropertyValue(UIA_ControlTypePropertyId, &ct.v)) && ct.v.vt == VT_I4 &&
                      (ct.v.lVal == UIA_HeaderControlTypeId || ct.v.lVal == UIA_HeaderItemControlTypeId ||
                       ct.v.lVal == UIA_ScrollBarControlTypeId || ct.v.lVal == UIA_ThumbControlTypeId);
          if (!skip) placed += walk(kid.get(), depth + 1);
        }
      }
      return placed;
    };
    auto read_batch = [&]() -> int { return walk(el_raw, 0); };

    // A grid with every row realised (no virtualization) is read in one call. Otherwise ask for
    // the row a page ahead: scrolling down brings it to the bottom of the view, so the page
    // above it (from the first missing row) is realised and read by the next batch.
    using clk = std::chrono::steady_clock;
    auto ms_since = [](clk::time_point t) {
      return static_cast<int>(std::chrono::duration_cast<std::chrono::milliseconds>(clk::now() - t).count());
    };
    int step = 1;
    auto timed_batch = [&]() {
      auto t = clk::now();
      int k = batch ? read_batch() : 0;
      out.ms_batch += ms_since(t);
      return k;
    };
    auto realise = [&](int r) -> bool {
      auto t = clk::now();
      winrpa::ComPtr<IUIAutomationElement> e;
      bool ok = SUCCEEDED(grid->GetItem(r, 0, e.put())) && e;
      // GetItem scrolls the row in, but in standard (non-recycling) virtualization WPF builds the
      // new rows' layout after the call returns: a batch read at once finds only a few of them
      // placed. Wait (up to 200 ms) until the cell has a rectangle that holds still for 10 ms.
      RECT prev{};
      for (int i = 0; ok && i < 20; ++i) {
        RECT rc{};
        if (FAILED(e->get_CurrentBoundingRectangle(&rc))) break;
        bool laid_out = rc.right > rc.left && rc.bottom > rc.top;
        if (laid_out && i > 0 && std::memcmp(&rc, &prev, sizeof rc) == 0) break;
        prev = rc;
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
      }
      out.ms_getitem += ms_since(t);
      return ok;
    };
    auto row_done = [&](int r) { return per_row[static_cast<std::size_t>(r - r0)] == cols; };
    if (batch) {
      int k = timed_batch();
      if (k > 0) step = std::max(1, k / std::max(1, cols) - 2);
    }
    for (int r = r0; r < r1; ++r) {
      if (winrpa::g_abort_requested.load(std::memory_order_acquire)) {
        out.error = "rpa_read_table() stopped by the kill-switch.";
        return out;
      }
      if (row_done(r)) continue;
      if (batch) {
        int ahead = std::min(r1 - 1, r + step - 1);
        if (ahead > r && realise(ahead)) {
          int k = timed_batch();
          if (k > 0) step = std::max(1, k / std::max(1, cols) - 2);
        }
        for (int tries = 0; tries < 2 && !row_done(r); ++tries) {
          if (!realise(r)) break;
          timed_batch();
        }
        if (row_done(r)) continue;
      }
      // No batch, or the batch could not place this row (no GridItem pattern, a cell outside
      // the tree): read its missing cells one by one.
      for (int c = 0; c < cols; ++c) {
        std::size_t k = static_cast<std::size_t>(r - r0) * cols + c;
        if (have[k]) continue;
        winrpa::ComPtr<IUIAutomationElement> cell;
        bool got = false;
        for (int tries = 0; tries < 3 && !got; ++tries) {
          if (tries) std::this_thread::sleep_for(std::chrono::milliseconds(50));
          got = SUCCEEDED(grid->GetItem(r, c, cell.put())) && cell;
        }
        if (!got) {
          out.error = "GridPattern::GetItem() returned no cell for row " + std::to_string(r + 1) +
                      ", column " + std::to_string(c + 1) + " of " + std::to_string(rows) +
                      " rows; the table was not read.";
          return out;
        }
        put(r, c, cell_text(cell.get()));
        out.single++;
      }
    }
    if (scroll && (out.pages > 1 || out.single > 0)) scroll->SetScrollPercent(hpos, vpos);
    out.ok = true;
    return out;
  });

  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }

  cpp11::writable::strings r_headers(static_cast<R_xlen_t>(res.headers.size()));
  for (std::size_t i = 0; i < res.headers.size(); ++i) {
    r_headers[static_cast<R_xlen_t>(i)] = res.headers[i];
  }
  cpp11::writable::strings r_cells(static_cast<R_xlen_t>(res.cells.size()));
  for (std::size_t i = 0; i < res.cells.size(); ++i) {
    r_cells[static_cast<R_xlen_t>(i)] = res.cells[i];
  }

  using namespace cpp11::literals;
  return cpp11::writable::list({
      "nrow"_nm = res.nrow,
      "ncol"_nm = res.ncol,
      "first"_nm = res.first,
      "count"_nm = res.count,
      "pages"_nm = res.pages,
      "single"_nm = res.single,
      "ms_getitem"_nm = res.ms_getitem,
      "ms_batch"_nm = res.ms_batch,
      "via"_nm = res.via,
      "headers"_nm = r_headers,
      "cells"_nm = r_cells
  });
#else
  (void)elem_xptr; (void)rows_from; (void)rows_to;
  winrpa::require_windows_or_stop("cpp_uia_read_table()");
  return cpp11::writable::list();
#endif
}

// ItemContainerPattern::FindItemByProperty on a list, tree or grid, which also finds items that
// are virtualised (not yet in the UIA tree). The found item is realised (VirtualizedItemPattern)
// and scrolled into view (ScrollItemPattern) unless realize is FALSE. property: "name",
// "automation_id" or "class_name". Returns list(element, how) or NULL when nothing matches.
[[cpp11::register]]
SEXP cpp_uia_find_item(SEXP elem_xptr, std::string property, std::string value, bool realize) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  PROPERTYID pid = 0;
  if (property == "name") pid = UIA_NamePropertyId;
  else if (property == "automation_id") pid = UIA_AutomationIdPropertyId;
  else if (property == "class_name") pid = UIA_ClassNamePropertyId;
  else cpp11::stop("property must be \"name\", \"automation_id\" or \"class_name\".");
  struct ItemRes { bool ok = false; std::string error; std::string how; IUIAutomationElement* item = nullptr; };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, pid, value, realize](IUIAutomation*) -> ItemRes {
    ItemRes out;
    winrpa::ComPtr<IUIAutomationItemContainerPattern> ic;
    if (FAILED(el_raw->GetCurrentPatternAs(UIA_ItemContainerPatternId, IID_IUIAutomationItemContainerPattern,
                                           reinterpret_cast<void**>(ic.put()))) || !ic) {
      out.error = "Element does not support UIA ItemContainerPattern.";
      return out;
    }
    winrpa::VariantGuard v;
    v.v.vt = VT_BSTR;
    v.v.bstrVal = SysAllocString(winrpa::utf8_to_wide(value).c_str());
    winrpa::ComPtr<IUIAutomationElement> item;
    HRESULT hr = ic->FindItemByProperty(nullptr, pid, v.v, item.put());
    out.ok = true;
    if (FAILED(hr) || !item) return out;
    out.how = "found";
    if (realize) {
      winrpa::ComPtr<IUIAutomationVirtualizedItemPattern> vi;
      if (SUCCEEDED(item->GetCurrentPatternAs(UIA_VirtualizedItemPatternId, IID_IUIAutomationVirtualizedItemPattern,
                                              reinterpret_cast<void**>(vi.put()))) && vi) {
        if (SUCCEEDED(vi->Realize())) out.how += "+realized";
      }
      winrpa::ComPtr<IUIAutomationScrollItemPattern> si;
      if (SUCCEEDED(item->GetCurrentPatternAs(UIA_ScrollItemPatternId, IID_IUIAutomationScrollItemPattern,
                                              reinterpret_cast<void**>(si.put()))) && si) {
        if (SUCCEEDED(si->ScrollIntoView())) out.how += "+scrolled";
      }
    }
    out.item = item.detach();
    return out;
  });
  if (!res.ok) cpp11::stop("%s", res.error.c_str());
  if (res.item == nullptr) return R_NilValue;
  using namespace cpp11::literals;
  return cpp11::writable::list({"element"_nm = winrpa::wrap_single_element(res.item), "how"_nm = res.how});
#else
  (void)elem_xptr; (void)property; (void)value; (void)realize;
  winrpa::require_windows_or_stop("cpp_uia_find_item()");
  return R_NilValue;
#endif
}

// One cell of a GridPattern element, fetched directly with GridPattern::GetItem. Unlike a find
// or a tree walk, this never visits the other rows, so it stays fast (and safe) on grids with
// thousands of rows. row and col are 0-based. Returns NULL when the grid has no such cell.
[[cpp11::register]]
SEXP cpp_uia_grid_cell(SEXP elem_xptr, int row, int col) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct CellRes {
    bool ok = false;
    std::string error;
    IUIAutomationElement* cell = nullptr;
  };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, row, col](IUIAutomation* uia) -> CellRes {
    CellRes out;
    winrpa::MsaaGrid msaa;
    if (msaa.open(el_raw)) {
      // GetItem would end the application: see MsaaGrid.
      out.ok = true;
      winrpa::ComPtr<IAccessible> ac;
      winrpa::ComPtr<IUIAutomationElement> found;
      if (row >= 0 && col >= 0 && row < msaa.rows && col < msaa.cols && msaa.cell(row, col, ac) &&
          SUCCEEDED(uia->ElementFromIAccessible(ac.get(), CHILDID_SELF, found.put())) && found) {
        out.cell = found.detach();
      }
      return out;
    }
    winrpa::ComPtr<IUIAutomationGridPattern> grid;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_GridPatternId, IID_IUIAutomationGridPattern,
        reinterpret_cast<void**>(grid.put()));
    if (FAILED(hr) || !grid) {
      out.error = "Element does not support UIA GridPattern.";
      return out;
    }
    int rows = 0;
    int cols = 0;
    grid->get_CurrentRowCount(&rows);
    grid->get_CurrentColumnCount(&cols);
    out.ok = true;
    if (row < 0 || col < 0 || row >= rows || col >= cols) {
      return out;
    }
    winrpa::ComPtr<IUIAutomationElement> cell;
    if (SUCCEEDED(grid->GetItem(row, col, cell.put())) && cell) {
      out.cell = cell.detach();
    }
    return out;
  });
  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }
  if (res.cell == nullptr) {
    return R_NilValue;
  }
  return winrpa::wrap_single_element(res.cell);
#else
  (void)elem_xptr;
  (void)row;
  (void)col;
  winrpa::require_windows_or_stop("cpp_uia_grid_cell()");
  return R_NilValue;
#endif
}

// The element at a screen point (physical pixels), normalised to the control view. With a
// control type, the nearest element of that type at or above it instead; NULL when there is
// none below the desktop. A hit test plus a walk up the parents never lists any element's
// children, so it stays fast where listing a container's children is slow (a WPF window whose
// collapsed view holds a non-virtualised grid takes over a minute to list its children).
[[cpp11::register]]
SEXP cpp_uia_element_at(double x, double y, std::string control_type) {
#ifdef _WIN32
  CONTROLTYPEID want = 0;
  const bool has_ctype = !control_type.empty();
  if (has_ctype && !winrpa::string_to_control_type(control_type, want)) {
    cpp11::stop("Unknown UIA control_type: '%s'.", control_type.c_str());
  }
  struct AtRes {
    bool ok = false;
    std::string error;
    IUIAutomationElement* found = nullptr;
  };
  auto res = winrpa::MtaComWorker::instance().submit([x, y, has_ctype, want](IUIAutomation* uia) -> AtRes {
    AtRes out;
    POINT pt{static_cast<LONG>(std::lround(x)), static_cast<LONG>(std::lround(y))};
    winrpa::ComPtr<IUIAutomationElement> hit;
    HRESULT hr = uia->ElementFromPoint(pt, hit.put());
    if (FAILED(hr) || !hit) {
      char buf[64];
      std::snprintf(buf, sizeof(buf), "HRESULT 0x%08lX", static_cast<unsigned long>(hr));
      out.error = std::string("UIA ElementFromPoint failed (") + buf + ").";
      return out;
    }
    winrpa::ComPtr<IUIAutomationTreeWalker> walker;
    winrpa::ComPtr<IUIAutomationElement> root;
    if (FAILED(uia->get_ControlViewWalker(walker.put())) || !walker ||
        FAILED(uia->GetRootElement(root.put())) || !root) {
      out.error = "Failed to acquire the UIA control-view walker.";
      return out;
    }
    winrpa::ComPtr<IUIAutomationElement> cur;
    if (FAILED(walker->NormalizeElement(hit.get(), cur.put())) || !cur) {
      cur = std::move(hit);
    }
    out.ok = true;
    for (int guard = 0; cur && guard < 64; ++guard) {
      BOOL is_root = FALSE;
      uia->CompareElements(cur.get(), root.get(), &is_root);
      if (is_root) break;
      CONTROLTYPEID ct = 0;
      cur->get_CurrentControlType(&ct);
      if (!has_ctype || ct == want) {
        out.found = cur.detach();
        return out;
      }
      winrpa::ComPtr<IUIAutomationElement> up;
      if (FAILED(walker->GetParentElement(cur.get(), up.put())) || !up) break;
      cur = std::move(up);
    }
    return out;
  });
  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }
  if (res.found == nullptr) {
    return R_NilValue;
  }
  return winrpa::wrap_single_element(res.found);
#else
  (void)x;
  (void)y;
  (void)control_type;
  winrpa::require_windows_or_stop("cpp_uia_element_at()");
  return R_NilValue;
#endif
}

#ifdef _WIN32
namespace winrpa {
// How the element under screen point `pt` relates to `target`: "self", "descendant" (a part of
// the target, such as a list row's name cell), "ancestor" (a container that does its own hit
// testing, such as a pane that owns a label), "other", or "none" when nothing answers.
static std::string point_relation(IUIAutomation* uia, IUIAutomationElement* target, POINT pt,
                                  std::string* hit_desc) {
  ComPtr<IUIAutomationElement> hit;
  if (FAILED(uia->ElementFromPoint(pt, hit.put())) || !hit) return "none";
  ComPtr<IUIAutomationTreeWalker> walker;
  ComPtr<IUIAutomationElement> root;
  if (FAILED(uia->get_RawViewWalker(walker.put())) || !walker ||
      FAILED(uia->GetRootElement(root.put())) || !root) {
    return "none";
  }
  if (hit_desc) {
    BSTR name = nullptr;
    CONTROLTYPEID ct = 0;
    hit->get_CurrentName(&name);
    hit->get_CurrentControlType(&ct);
    *hit_desc = control_type_to_string(ct) + " \"" + (name ? bstr_to_utf8(name) : std::string()) + "\"";
    if (name) SysFreeString(name);
  }
  BOOL same = FALSE;
  uia->CompareElements(hit.get(), target, &same);
  if (same) return "self";
  // Up from the hit: meeting the target makes the hit a descendant.
  hit->AddRef();
  ComPtr<IUIAutomationElement> cur(hit.get());
  for (int guard = 0; cur && guard < 64; ++guard) {
    ComPtr<IUIAutomationElement> up;
    if (FAILED(walker->GetParentElement(cur.get(), up.put())) || !up) break;
    BOOL is_root = FALSE;
    uia->CompareElements(up.get(), root.get(), &is_root);
    if (is_root) break;
    uia->CompareElements(up.get(), target, &same);
    if (same) return "descendant";
    cur = std::move(up);
  }
  // Up from the target: meeting the hit makes the hit an ancestor.
  target->AddRef();
  ComPtr<IUIAutomationElement> t(target);
  for (int guard = 0; t && guard < 64; ++guard) {
    ComPtr<IUIAutomationElement> up;
    if (FAILED(walker->GetParentElement(t.get(), up.put())) || !up) break;
    BOOL is_root = FALSE;
    uia->CompareElements(up.get(), root.get(), &is_root);
    if (is_root) break;
    uia->CompareElements(up.get(), hit.get(), &same);
    if (same) return "ancestor";
    t = std::move(up);
  }
  return "other";
}
}  // namespace winrpa
#endif

// Where a mouse click on `elem_xptr` should go, given the centre (x, y) of its visible part and the
// screen rectangle (sl, st, sr, sb; right and bottom exclusive).
//
// relation: how the element at (x, y) relates to the target (see point_relation). When it is
// "other", the target's rectangle runs under something else: a list row wider than the list's
// visible area has its centre under the scroll bar or a pane beside the list. The rectangle is
// then clipped to each container in turn (the control-view ancestors), and the centre of each
// clipped rectangle is hit-tested; the first that reaches the target or a part of it is returned
// with found = TRUE. Failing that: the target clipped to each ancestor of the element under the
// centre (for list items that have no parent in the tree), the target's own clickable point
// (GetClickablePoint), then points along the middle row and column of its visible part.
// A point is only returned as found after the hit test confirms it; `via` names the step.
[[cpp11::register]]
cpp11::writable::list cpp_uia_click_point(SEXP elem_xptr, double x, double y,
                                          double sl, double st, double sr, double sb) {
  using namespace cpp11::literals;
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct Res {
    std::string relation, hit, via;
    bool found = false;
    double px = 0, py = 0;
  };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw, x, y, sl, st, sr, sb](IUIAutomation* uia) -> Res {
    Res out;
    POINT pt{static_cast<LONG>(std::lround(x)), static_cast<LONG>(std::lround(y))};
    out.relation = winrpa::point_relation(uia, el_raw, pt, &out.hit);
    if (out.relation != "other") return out;
    auto reaches = [&](POINT q) {
      const std::string r = winrpa::point_relation(uia, el_raw, q, nullptr);
      return r == "self" || r == "descendant";
    };
    RECT run{};
    if (FAILED(el_raw->get_CurrentBoundingRectangle(&run))) return out;
    run.left = std::max<LONG>(run.left, static_cast<LONG>(sl));
    run.top = std::max<LONG>(run.top, static_cast<LONG>(st));
    run.right = std::min<LONG>(run.right, static_cast<LONG>(sr));
    run.bottom = std::min<LONG>(run.bottom, static_cast<LONG>(sb));
    const RECT vis = run;
    winrpa::ComPtr<IUIAutomationTreeWalker> walker;
    winrpa::ComPtr<IUIAutomationElement> root;
    if (SUCCEEDED(uia->get_ControlViewWalker(walker.put())) && walker &&
        SUCCEEDED(uia->GetRootElement(root.put())) && root) {
      el_raw->AddRef();
      winrpa::ComPtr<IUIAutomationElement> cur(el_raw);
      POINT last = pt;
      for (int guard = 0; guard < 64; ++guard) {
        winrpa::ComPtr<IUIAutomationElement> up;
        if (FAILED(walker->GetParentElement(cur.get(), up.put())) || !up) break;
        BOOL is_root = FALSE;
        uia->CompareElements(up.get(), root.get(), &is_root);
        if (is_root) break;
        RECT r{};
        if (SUCCEEDED(up->get_CurrentBoundingRectangle(&r)) && r.right > r.left && r.bottom > r.top) {
          RECT c{std::max(run.left, r.left), std::max(run.top, r.top),
                 std::min(run.right, r.right), std::min(run.bottom, r.bottom)};
          if (c.right <= c.left || c.bottom <= c.top) break;
          run = c;
          POINT q{(run.left + run.right) / 2, (run.top + run.bottom) / 2};
          if ((q.x != last.x || q.y != last.y) && reaches(q)) {
            out.found = true;
            out.px = q.x;
            out.py = q.y;
            out.via = "container";
            return out;
          }
          last = q;
        }
        cur = std::move(up);
      }
    }
    // A realized item of a virtualized list (Explorer's file list) can have no parent in the tree.
    // The element under the centre is then the only route to the container: clip the target to
    // each of that element's ancestors in turn (a scroll bar, then the list that owns it).
    if (walker && root) {
      winrpa::ComPtr<IUIAutomationElement> hit;
      if (SUCCEEDED(uia->ElementFromPoint(pt, hit.put())) && hit) {
        winrpa::ComPtr<IUIAutomationElement> cur = std::move(hit);
        for (int guard = 0; cur && guard < 64; ++guard) {
          BOOL is_root = FALSE;
          uia->CompareElements(cur.get(), root.get(), &is_root);
          if (is_root) break;
          RECT r{};
          if (SUCCEEDED(cur->get_CurrentBoundingRectangle(&r))) {
            RECT c{std::max(vis.left, r.left), std::max(vis.top, r.top),
                   std::min(vis.right, r.right), std::min(vis.bottom, r.bottom)};
            if (c.right > c.left && c.bottom > c.top) {
              POINT q{(c.left + c.right) / 2, (c.top + c.bottom) / 2};
              if ((q.x != pt.x || q.y != pt.y) && reaches(q)) {
                out.found = true;
                out.px = q.x;
                out.py = q.y;
                out.via = "hit_container";
                return out;
              }
            }
          }
          winrpa::ComPtr<IUIAutomationElement> up;
          if (FAILED(walker->GetParentElement(cur.get(), up.put())) || !up) break;
          cur = std::move(up);
        }
      }
    }
    POINT cp{0, 0};
    BOOL got = FALSE;
    if (SUCCEEDED(el_raw->GetClickablePoint(&cp, &got)) && got &&
        cp.x >= static_cast<LONG>(sl) && cp.y >= static_cast<LONG>(st) &&
        cp.x < static_cast<LONG>(sr) && cp.y < static_cast<LONG>(sb) && reaches(cp)) {
      out.found = true;
      out.px = cp.x;
      out.py = cp.y;
      out.via = "clickable_point";
      return out;
    }
    // Last, points along the middle row and column of the visible rectangle.
    static const double fr[] = {0.25, 0.75, 0.125, 0.375, 0.625, 0.875};
    const LONG midx = (vis.left + vis.right) / 2, midy = (vis.top + vis.bottom) / 2;
    for (double f : fr) {
      POINT qs[2] = {{vis.left + static_cast<LONG>((vis.right - vis.left) * f), midy},
                     {midx, vis.top + static_cast<LONG>((vis.bottom - vis.top) * f)}};
      for (const POINT& q : qs) {
        if (q.x < vis.left || q.x >= vis.right || q.y < vis.top || q.y >= vis.bottom) continue;
        if (reaches(q)) {
          out.found = true;
          out.px = q.x;
          out.py = q.y;
          out.via = "sample";
          return out;
        }
      }
    }
    return out;
  });
  return cpp11::writable::list({
      "relation"_nm = res.relation, "hit"_nm = res.hit, "found"_nm = res.found,
      "x"_nm = res.px, "y"_nm = res.py, "via"_nm = res.via});
#else
  (void)elem_xptr; (void)x; (void)y; (void)sl; (void)st; (void)sr; (void)sb;
  winrpa::require_windows_or_stop("cpp_uia_click_point()");
  return cpp11::writable::list();
#endif
}

// The element with the keyboard focus, normalised to the control view; NULL when no element has
// it (the hit is the desktop, or the focus is moving between windows).
[[cpp11::register]]
SEXP cpp_uia_focused() {
#ifdef _WIN32
  struct FocusRes {
    bool ok = false;
    std::string error;
    IUIAutomationElement* found = nullptr;
  };
  auto res = winrpa::MtaComWorker::instance().submit([](IUIAutomation* uia) -> FocusRes {
    FocusRes out;
    winrpa::ComPtr<IUIAutomationElement> hit;
    HRESULT hr = uia->GetFocusedElement(hit.put());
    if (hr == static_cast<HRESULT>(UIA_E_ELEMENTNOTAVAILABLE) || (SUCCEEDED(hr) && !hit)) {
      out.ok = true;
      return out;
    }
    if (FAILED(hr)) {
      char buf[64];
      std::snprintf(buf, sizeof(buf), "HRESULT 0x%08lX", static_cast<unsigned long>(hr));
      out.error = std::string("UIA GetFocusedElement failed (") + buf + ").";
      return out;
    }
    winrpa::ComPtr<IUIAutomationTreeWalker> walker;
    winrpa::ComPtr<IUIAutomationElement> cur;
    if (SUCCEEDED(uia->get_ControlViewWalker(walker.put())) && walker) {
      walker->NormalizeElement(hit.get(), cur.put());
    }
    if (!cur) cur = std::move(hit);
    winrpa::ComPtr<IUIAutomationElement> root;
    BOOL is_root = FALSE;
    if (SUCCEEDED(uia->GetRootElement(root.put())) && root) {
      uia->CompareElements(cur.get(), root.get(), &is_root);
    }
    out.ok = true;
    if (!is_root) out.found = cur.detach();
    return out;
  });
  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }
  if (res.found == nullptr) {
    return R_NilValue;
  }
  return winrpa::wrap_single_element(res.found);
#else
  winrpa::require_windows_or_stop("cpp_uia_focused()");
  return R_NilValue;
#endif
}

// Row and column counts and column headers of a GridPattern element, without reading cells.
[[cpp11::register]]
cpp11::writable::list cpp_uia_grid_info(SEXP elem_xptr) {
#ifdef _WIN32
  IUIAutomationElement* el_raw = winrpa::unwrap_element_or_stop(elem_xptr);
  struct InfoRes {
    bool ok = false;
    std::string error;
    int nrow = 0;
    int ncol = 0;
    std::vector<std::string> headers;
  };
  auto res = winrpa::MtaComWorker::instance().submit([el_raw](IUIAutomation* uia) -> InfoRes {
    InfoRes out;
    winrpa::MsaaGrid msaa;
    if (msaa.open(el_raw)) {
      out.ok = true;
      out.nrow = msaa.rows;
      out.ncol = msaa.cols;
      msaa.headers(out.headers);
      return out;
    }
    winrpa::ComPtr<IUIAutomationGridPattern> grid;
    HRESULT hr = el_raw->GetCurrentPatternAs(
        UIA_GridPatternId, IID_IUIAutomationGridPattern,
        reinterpret_cast<void**>(grid.put()));
    if (FAILED(hr) || !grid) {
      out.error = "Element does not support UIA GridPattern.";
      return out;
    }
    grid->get_CurrentRowCount(&out.nrow);
    grid->get_CurrentColumnCount(&out.ncol);
    winrpa::ComPtr<IUIAutomationTablePattern> tbl;
    if (SUCCEEDED(el_raw->GetCurrentPatternAs(
            UIA_TablePatternId, IID_IUIAutomationTablePattern,
            reinterpret_cast<void**>(tbl.put()))) &&
        tbl) {
      winrpa::ComPtr<IUIAutomationElementArray> hdr_arr;
      if (SUCCEEDED(tbl->GetCurrentColumnHeaders(hdr_arr.put())) && hdr_arr) {
        int hlen = 0;
        hdr_arr->get_Length(&hlen);
        for (int c = 0; c < hlen; ++c) {
          winrpa::ComPtr<IUIAutomationElement> hel;
          std::string h;
          if (SUCCEEDED(hdr_arr->GetElement(c, hel.put())) && hel) {
            winrpa::BstrGuard b;
            hel->get_CurrentName(b.put());
            h = winrpa::bstr_to_utf8(b.get());
          }
          out.headers.push_back(std::move(h));
        }
      }
    }
    if (out.headers.empty() && out.ncol > 0) {
      // WPF's DataGrid answers TablePattern with no headers; its HeaderItem children are there.
      winrpa::ComPtr<IUIAutomationCondition> hc;
      VARIANT v; VariantInit(&v); v.vt = VT_I4; v.lVal = UIA_HeaderItemControlTypeId;
      winrpa::ComPtr<IUIAutomationElementArray> arr;
      if (SUCCEEDED(uia->CreatePropertyCondition(UIA_ControlTypePropertyId, v, hc.put())) && hc &&
          SUCCEEDED(el_raw->FindAll(TreeScope_Descendants, hc.get(), arr.put())) && arr) {
        int n = 0;
        arr->get_Length(&n);
        for (int c = 0; n == out.ncol && c < n; ++c) {
          winrpa::ComPtr<IUIAutomationElement> hel;
          winrpa::BstrGuard b;
          if (SUCCEEDED(arr->GetElement(c, hel.put())) && hel) hel->get_CurrentName(b.put());
          out.headers.push_back(winrpa::bstr_to_utf8(b.get()));
        }
      }
    }
    out.ok = true;
    return out;
  });
  if (!res.ok) {
    cpp11::stop("%s", res.error.c_str());
  }
  cpp11::writable::strings r_headers(static_cast<R_xlen_t>(res.headers.size()));
  for (std::size_t i = 0; i < res.headers.size(); ++i) {
    r_headers[static_cast<R_xlen_t>(i)] = res.headers[i];
  }
  using namespace cpp11::literals;
  return cpp11::writable::list({
      "nrow"_nm = res.nrow,
      "ncol"_nm = res.ncol,
      "headers"_nm = r_headers
  });
#else
  (void)elem_xptr;
  winrpa::require_windows_or_stop("cpp_uia_grid_info()");
  return cpp11::writable::list();
#endif
}
