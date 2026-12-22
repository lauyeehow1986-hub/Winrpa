// Print the DPI awareness of running processes, as Windows reports it.
//   dpiof <pid> [<pid> ...]   ->   <pid> unaware|system|per_monitor|per_monitor_v2|unaware_gdi_scaled|error
#include <windows.h>
#include <cstdio>
#include <cstdlib>

int main(int argc, char** argv) {
  for (int i = 1; i < argc; ++i) {
    const DWORD pid = static_cast<DWORD>(std::strtoul(argv[i], nullptr, 10));
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!h) { std::printf("%lu error\n", pid); continue; }
    DPI_AWARENESS_CONTEXT c = GetDpiAwarenessContextForProcess(h);
    CloseHandle(h);
    const char* name = "unknown";
    if (AreDpiAwarenessContextsEqual(c, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)) name = "per_monitor_v2";
    else if (AreDpiAwarenessContextsEqual(c, DPI_AWARENESS_CONTEXT_UNAWARE_GDISCALED)) name = "unaware_gdi_scaled";
    else switch (GetAwarenessFromDpiAwarenessContext(c)) {
      case DPI_AWARENESS_UNAWARE: name = "unaware"; break;
      case DPI_AWARENESS_SYSTEM_AWARE: name = "system"; break;
      case DPI_AWARENESS_PER_MONITOR_AWARE: name = "per_monitor"; break;
      default: break;
    }
    std::printf("%lu %s\n", pid, name);
  }
  return 0;
}
