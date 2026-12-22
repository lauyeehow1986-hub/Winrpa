// dpiscale: read or set the display scale of the primary display, live (no sign-out).
//   dpiscale get          prints "current=<pct> recommended=<pct> min=<pct> max=<pct>"
//   dpiscale set <pct>    sets the scale, then prints the same line
// Windows has no documented call for this. Settings > Display uses DisplayConfigSetDeviceInfo
// with the undocumented info types -3 (get) and -4 (set): the values are steps relative to the
// display's recommended scale, in the list below. Reset by hand in Settings > Display > Scale.
#include <windows.h>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <cstring>

static const int kScales[] = {100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500};
static const int kCount = sizeof(kScales) / sizeof(kScales[0]);

struct ScaleGet {
  DISPLAYCONFIG_DEVICE_INFO_HEADER header;
  INT32 minRel, curRel, maxRel;
};
struct ScaleSet {
  DISPLAYCONFIG_DEVICE_INFO_HEADER header;
  INT32 rel;
};

static bool primary_source(LUID* adapter, UINT32* id) {
  UINT32 np = 0, nm = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &np, &nm) != ERROR_SUCCESS) return false;
  std::vector<DISPLAYCONFIG_PATH_INFO> paths(np);
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(nm);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &np, paths.data(), &nm, modes.data(), nullptr) != ERROR_SUCCESS) return false;
  for (UINT32 i = 0; i < np; ++i) {
    const UINT32 mi = paths[i].sourceInfo.modeInfoIdx;
    if (mi < nm && modes[mi].infoType == DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE &&
        modes[mi].sourceMode.position.x == 0 && modes[mi].sourceMode.position.y == 0) {
      *adapter = paths[i].sourceInfo.adapterId;
      *id = paths[i].sourceInfo.id;
      return true;
    }
  }
  return false;
}

static bool get(LUID a, UINT32 id, int* cur, int* rec, int* lo, int* hi) {
  ScaleGet g{};
  g.header.type = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(-3);
  g.header.size = sizeof(g);
  g.header.adapterId = a;
  g.header.id = id;
  if (DisplayConfigGetDeviceInfo(&g.header) != ERROR_SUCCESS) return false;
  const int r = std::abs(g.minRel);
  if (r >= kCount || r + g.curRel < 0 || r + g.curRel >= kCount || r + g.maxRel >= kCount) return false;
  *rec = kScales[r];
  *cur = kScales[r + g.curRel];
  *lo = kScales[r + g.minRel];
  *hi = kScales[r + g.maxRel];
  return true;
}

int main(int argc, char** argv) {
  LUID a{};
  UINT32 id = 0;
  if (!primary_source(&a, &id)) { std::fprintf(stderr, "no primary display source\n"); return 2; }
  int cur, rec, lo, hi;
  if (!get(a, id, &cur, &rec, &lo, &hi)) { std::fprintf(stderr, "could not read the scale\n"); return 2; }
  if (argc == 3 && std::strcmp(argv[1], "set") == 0) {
    const int want = std::atoi(argv[2]);
    int wi = -1, ri = -1;
    for (int i = 0; i < kCount; ++i) { if (kScales[i] == want) wi = i; if (kScales[i] == rec) ri = i; }
    if (wi < 0 || want < lo || want > hi) {
      std::fprintf(stderr, "scale %d%% is not offered for this display (%d-%d%%)\n", want, lo, hi);
      return 3;
    }
    ScaleSet s{};
    s.header.type = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(-4);
    s.header.size = sizeof(s);
    s.header.adapterId = a;
    s.header.id = id;
    s.rel = wi - ri;
    const LONG rc = DisplayConfigSetDeviceInfo(&s.header);
    if (rc != ERROR_SUCCESS) { std::fprintf(stderr, "DisplayConfigSetDeviceInfo failed (%ld)\n", rc); return 4; }
    if (!get(a, id, &cur, &rec, &lo, &hi)) { std::fprintf(stderr, "could not read the scale back\n"); return 2; }
    if (cur != want) { std::fprintf(stderr, "asked for %d%%, display reports %d%%\n", want, cur); return 5; }
  } else if (!(argc == 2 && std::strcmp(argv[1], "get") == 0)) {
    std::fprintf(stderr, "usage: dpiscale get | dpiscale set <percent>\n");
    return 1;
  }
  std::printf("current=%d recommended=%d min=%d max=%d\n", cur, rec, lo, hi);
  return 0;
}
