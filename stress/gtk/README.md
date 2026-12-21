# CardioSys, GTK 3 and GTK 4

CardioSys as a GTK app: one Python file, [cardiosys_gtk.py](cardiosys_gtk.py), that builds on
GTK 3 or GTK 4 (`--gtk 3` or `--gtk 4`) through PyGObject. It has the same workflow, data and
event log as the other builds (`%TEMP%\cardiosys\gtk3-events.jsonl` or `gtk4-events.jsonl`).
It is a synthetic test target for winrpa, not medical software.

## Install

GTK on Windows comes from MSYS2. The tests used the MSYS2 base archive of 2026-12-16
(`msys2-base-x86_64-20261216.sfx.exe` from the msys2-installer releases on GitHub), unpacked
into the user profile, so it needs no installer and no admin rights:

```powershell
.\msys2-base-x86_64-20261216.sfx.exe -y -o"$env:USERPROFILE\"
```

Its first start sets up the pacman keyring. Then, from the MSYS2 shell, update it and add the
UCRT64 packages:

```powershell
& "$env:USERPROFILE\msys64\usr\bin\bash.exe" -lc "pacman -Syuu --noconfirm"
```

```powershell
& "$env:USERPROFILE\msys64\usr\bin\bash.exe" -lc "pacman -S --needed --noconfirm mingw-w64-ucrt-x86_64-gtk3 mingw-w64-ucrt-x86_64-gtk4 mingw-w64-ucrt-x86_64-python mingw-w64-ucrt-x86_64-python-gobject"
```

The tests used **GTK 3.24.52**, **GTK 4.24.2**, Python 3.14.11 and PyGObject 3.58.2 (UCRT64).
The runner starts `msys64\ucrt64\bin\pythonw.exe` directly; nothing is added to `PATH`. Set
`CIS_PYTHONW_GTK` to use another one.

```powershell
& "$env:USERPROFILE\msys64\ucrt64\bin\pythonw.exe" stress\gtk\cardiosys_gtk.py --gtk 4 --chaos 0.2 --seed 11 --fast
```

Options: `--gtk 3|4` (default 3), `--chaos`, `--seed`, `--fast`, `--rows` (default 2000) and
`--data`. At start the app writes `home_button.png` (the icon it shows) and `home_icon.png`
(the template the adapter looks for) next to itself; both are committed.

## What the app shows the robot

- **Process `pythonw.exe`.** Titles are "CardioSys — Sign in", then "CardioSys — GTK 3" or
  "CardioSys — GTK 4". The app is a `Gtk.Application` with `NON_UNIQUE`, so a second copy
  starts its own process instead of handing over to the first.
- **No UIA inside either window.** GTK 3's accessibility layer is ATK, which has no Windows
  bridge. GTK 4 can expose UIA through AccessKit, but MSYS2 builds it with that backend off:
  `libgtk-4-1.dll` carries the string "accesskit - Disabled during GTK build". So
  `rpa_inspect_tree()` finds:
  - GTK 3: one window of class `gdkWindowToplevel` with the native title bar (system menu,
    Minimize, Maximize, Close), and nothing inside it;
  - GTK 4: one window of class `gdkSurfaceToplevel` and nothing at all below it. GTK 4 draws
    its own title bar, and its window rectangle includes a drop shadow round the visible frame.
- **Window position.** GTK 3 honours `move()` (the main window comes up at 120,80). GTK 4 has
  no API to place a window, so Windows picks the spot, which changes from run to run.
- **Warnings are separate top-level windows of the same process.** GTK 3 uses a
  `Gtk.MessageDialog` captioned "CardioSys" (under `--chaos` it is moved to a random spot over
  the main window); GTK 4 uses `Gtk.AlertDialog`, whose window is captioned ".". Neither has
  any UIA content: the text and buttons are read by OCR.
- **Save As is the Windows shell dialog in both** (`#32770`, captioned "Save report as", file
  name box `1001`): GTK 3's `Gtk.FileChooserNative` and GTK 4's `Gtk.FileDialog` both hand over
  to it, so it is fully readable by UIA.
- **The worklist** is a `TreeView` in GTK 3 and a `ColumnView` in GTK 4. Only the rows on screen
  are drawn; a far row is reached by searching (the app selects it and scrolls to it).
- **Home is an icon-only button** (24 × 24 px), found by the image template `home_icon.png`.

The adapter is [../R/gtk.R](../R/gtk.R) (`gtk_adapter(root, 3L)` or `gtk_adapter(root, 4L)`).

## Results

Both builds ran `run_stress.R gtk3|gtk4 9 --direct --fast --chaos 0.3 --seed 21 --answer-no-once`
(the Kivy and Dear PyGui settings): 108 rows each, the last of every round a procedure number
that does not exist.

| Build | ok / not found / failed | Dialogs | Retried steps | Log mismatches | Valid PDFs | Mean / max s per row | p95 step | Label words read | Verdict |
|---|---|---|---|---|---|---|---|---|---|
| GTK 3.24.52 | 99 / 9 / 0 | 357 | 1 | 0 | 99 | 8.7 / 13.7 | 1.30 s | 2079 / 2376 | **S-pass** |
| GTK 4.24.2 | 99 / 9 / 0 | 351 | 1 | 0 | 99 | 9.4 / 13.5 | 1.50 s | 2277 / 2376 | **S-pass** |

The one retried step in each is the warning answered No on purpose. OCR missed "Sex" on every
record page in both builds, and "Export PDF" on GTK 3's (the label count); no step failed
because of it.

## What the first runs found

- **GTK 3: a tab that stopped answering.** The app first held a tab change ("Record not filled",
  then No) by stopping GtkNotebook's `switch-page` signal. After that, clicking the same tab
  again never emitted `switch-page`, so the first 9-round run failed one row (98 / 9 / 1, the
  step timed out three times; 0 log mismatches). The app now lets the switch finish and then
  goes back to Medications before it asks.
- **GTK 4: the app ran out of GDI objects and crashed.** The first 9-round GTK 4 run stopped in
  round 5 (45 / 4 / 59): the app printed `_create_dc_and_bitmap:CreateCompatibleDC` and a
  `gsk_cairo_blur_surface` assertion, and its process was gone. Sampling `GetGuiResources` in a
  1-round run showed the count climbing about 215 per row (about 80 for each warning window; the
  same with `GSK_RENDERER=cairo` and `gl`) towards Windows' limit of 10,000 per process. A probe
  that only opened warnings reached 9,962, printed `CreateDIBSection failed` and GSK "out of
  memory" drawing failures, and ended with a segmentation fault. The CSS rule
  `window.csd { transition: none; }` stopped it (0 per warning in the probe; `box-shadow: none`
  did too, but changes how the window looks). In the 9-round runs after it, the count peaked at 255 and
  ended at 104. Why the transition keeps the objects was not investigated.
- **A crashed app now stops the run.** When the GTK 4 app died, each later row still tried
  every step and failed it within a second ("Element is no longer valid"), with no evidence
  files. The adapter now checks whether the app's process is still there when the window cannot
  be read and, if it is gone, raises `cis_gtk_app_gone` (a `cis_session_lost`), which stops the
  run with that message. A failed attempt also keeps its text dump when the window cannot be
  read. Checked by stopping the app (its PID only) during a 4-row run: the run stopped 2.7 s
  later, after the first row, with "the GTK 4 app (pid ...) has exited".
- **A not-found row could end before its prompt was answered.** The adapter marked the row
  "not found" as soon as OCR read "No procedure found", even when the OK button was not drawn yet
  and the click had to wait for the next read. In a GTK 3 run that happened in 4 of 9 rounds: the
  next row answered the prompt in three, and the last one was still open
  when the run ended (the row results were right). The mark now stands only once OK is clicked.
