# E1: display scaling (DPI)

Does winrpa click the right place when Windows scales the display? This folder measures it
two ways:

1. **A probe matrix.** Every combination of the robot's own DPI mode, the target app's DPI
   mode, the display scale and the way winrpa finds the click point. The probe logs where each
   press landed, so the error is measured in pixels, not just hit or miss.
2. **The CardioSys 9-round runs** of six builds at each scale (`run_rounds.sh`).

Everything here is a synthetic test target, not medical software.

## Tools

Build them with the Visual Studio 2026 C++ tools (`Microsoft Visual Studio\18\Community`; `build_msvc.cmd` calls its `vcvars64.bat`). The
output goes to `build\`, which is git-ignored.

```powershell
cmd /c stress\dpi\build_msvc.cmd
```

- **`dpiscale.exe`** reads or sets the primary display's scale, live, with no sign-out:
  `dpiscale get` prints `current=100 recommended=125 min=100 max=175`; `dpiscale set 150`
  sets it and reads it back (exit 3 if the scale is not offered, 5 if the readback differs).
  Windows has no documented call for this. It uses the same `DisplayConfigSetDeviceInfo` call
  as Settings > Display, with the undocumented info types -3 and -4. Every script that changes
  the scale puts back the starting scale when it ends, including after an error or Ctrl+C.
  If anything goes wrong, reset it by hand in Settings > Display > Scale.
- **`dpi-probe-unaware.exe`, `dpi-probe-system.exe`, `dpi-probe-pmv2.exe`** are one Win32
  program ([probe.cpp](probe.cpp)) built three times, with manifests that declare it DPI
  unaware, system aware, or per-monitor v2 aware. The window "DPI probe <mode>" has five
  buttons, Alpha to Echo, at the corners and centre. Each button's position is scaled by the
  window's DPI. The probe writes JSON lines to `--log`: its layout (DPI, client size, button
  rectangles) at start and after every DPI or display change, and every mouse press, in its
  own client coordinates, with the control it landed on.
- **`dpiof.exe <pid>...`** prints the DPI awareness of each process
  (`GetDpiAwarenessContextForProcess`).

## The new winrpa option

winrpa sets its process's DPI awareness the first time it needs it (waits, image, OCR, the
recorder). Windows allows that once per process. The mode used to be fixed at per-monitor v2.
It can now be chosen, so the matrix can run winrpa as each kind of client:

```r
options(winrpa.dpi_awareness = "unaware")  # or "system", "per_monitor", "per_monitor_v2"
library(winrpa)
rpa_try_enable_dpi_awareness()$awareness
```

The option must be set before winrpa's first DPI call in the process. Once the mode is set,
a later call reports `already_locked = TRUE`. An unknown mode is an error before anything is
changed.

## Probe matrix

```bash
stress/dpi/run_matrix.sh <out-dir> <templates-dir> 100 125 150 175
```

For each scale, four R processes (robot modes unaware, system, per_monitor, per_monitor_v2)
each click the five buttons of all three probes in five ways:

| method | winrpa call |
|---|---|
| `uia_mouse` | `rpa_click(el, method = "mouse")` at the UIA element |
| `coords` | `rpa_mouse_click()` at the centre of the element's UIA rectangle |
| `image` | `rpa_click_image()` with templates captured at 100% |
| `ocr` | `rpa_click_text(label, region = window)` |
| `post` | `rpa_post_click(el)` (a window message, no mouse) |

There are two phases. In **fresh**, the probes are started after the scale is set. In
**live**, they are started at 100% and the scale is changed while they are open. The live
probes are started from the shell script: probes that `probe_run.R --phase start` launched were
gone by the time the next R process looked for them. The error is the distance from the
button's centre, converted to physical screen pixels. `summarise.R <out-dir>` totals the
`clicks.csv` that the runs append to.

The templates come from one fresh run at 100% with `--capture`:

```bash
Rscript stress/dpi/probe_run.R --robot per_monitor_v2 --scale 100 --phase fresh --out <dir> --capture --templates <templates-dir>
```

### What the probes did at each scale

| | fresh | live (started at 100%) |
|---|---|---|
| per-monitor v2 probe | DPI 120 / 144 / 168 | re-laid out at 120 / 144 / 168 on `WM_DPICHANGED` |
| system-aware probe | DPI 120 / 144 / 168 | stayed at 96, scaled by Windows |
| unaware probe | 96, scaled by Windows | 96, scaled by Windows |

The system-aware probe started *after* a live scale change got the new DPI, not the DPI the
session started with.

### Results

Display 1920×1080, one monitor; this display offers 100–175%. 2,100 clicks: 4 scales ×
4 robots × 3 probes × 5 methods × 5 buttons, plus the live phase at 125/150/175.

| method | hit | other | largest error (physical px) at 100 / 125 / 150 / 175% |
|---|---|---|---|
| `uia_mouse` | 420/420 | — | 0 / 1.2 / 2.1 / 2.5 |
| `coords` | 420/420 | — | 0 / 1.2 / 2.1 / 2.5 |
| `post` | 420/420 | — | 0 / 2.1 / 1.0 / 0.7 |
| `ocr` | 420/420 | — | 2.2 / 10.6 / 4.0 / 5.7 |
| `image` | 95/420 | 325 timeouts | 0 / 1.2 / 2.1 / 2.5 (on the hits) |

- **No click landed on the wrong control**, with any robot mode, probe mode, scale or phase.
- **Image templates match only at the scale they were captured at.** Every failure was
  "Timed out after 3.00s waiting for image '…' (threshold 0.90)", within the 3 s timeout.
  The one exception is the unaware robot against the 96-DPI probes that Windows scales. It
  sees them through a scaled-down capture (see below) and found 35 of 45 at 125–175%. No robot
  found any template on a probe drawn at 120, 144 or 168 DPI.
- **UIA rectangles are in the robot's own coordinates.** The unaware robot reads the screen as
  1536×864 at 125% and 1097×617 at 175%, and its UIA rectangles are on that grid. The aware
  robots read 1920×1080. `coords_run.sh` and `coords_check.R` record this for every robot mode
  without clicking.

### winrpa bugs this found, now fixed

Before the fix, the unaware robot's OCR clicks missed at 125–175%. Of 5 per probe, 2 landed
on empty window space or on the wrong button, 110–700 physical px away, and 3 timed out. The
UIA, coordinate and posted clicks of the same robot hit.

1. **The screen capture was not in the caller's coordinates.** In an unaware process at 125%,
   `GetSystemMetrics` gives a 1536×864 screen, but `BitBlt` from the screen DC copies
   physical pixels. So the capture was the top-left 1536×864 physical pixels, not the whole
   screen scaled down. The probe window sat at the same pixel positions as in a 1920×1080
   capture. OCR and image matching then turned positions in that crop into clicks on the
   scaled grid. Screen captures (`rpa_screenshot()` of the screen or a region, image matching,
   OCR, the recorder's click patches) now go through `blit_screen()` in
   `src/image_match.cpp`. A window capture (`PrintWindow`) is unchanged. When the calling
   thread's screen size differs from the physical one, it copies the matching physical
   rectangle and scales it to the caller's size. That rectangle is read under a per-monitor
   aware thread context. One scale factor is used for the whole virtual screen. That was
   checked on a single monitor only; with monitors at different scales it may not be right.
2. **OCR read no words from the scaled capture when upscaling.** With fix 1 alone, the unaware
   robot's `rpa_ocr()` at 125% found the labels at `scale = 1` but returned no words at all at
   `scale = 2` or `3`, the scales `rpa_click_text()` tries. So all 90 of those OCR clicks
   timed out. After setting every captured pixel's alpha to 255 (`capture_screen_bgra()`),
   all scales read the labels, and the matrix above is with both fixes. That the alpha caused
   it is inferred from this before and after; the alpha the scaled copy left was not read.

## CardioSys 9-round runs

```bash
stress/dpi/run_rounds.sh <out-dir> 100 125 150 175
```

Runs `stress/run_stress.R` with 9 rounds for win32, win32-50k-x86 (an unaware build), wpf,
qt, electron and dearpygui at each scale. winrpa uses its default per-monitor v2 mode. While
each build runs, `dpiof.exe` records the DPI awareness of the process that owns its CardioSys
window (`<scale>/<app>.awareness`).
Set `ONLY` to run some of the builds, for example `ONLY="wpf dearpygui" ROUNDS=9`.
The runs load the first winrpa on `R_LIBS`, else the one in the user library: point `R_LIBS` at
the build under test. `rounds.log` records the path and build time of the winrpa that loaded.

Results: see the E1 section of [../REPORT.md](../REPORT.md).
