# CardioSys, Kivy

CardioSys as a Kivy app: one Python file, [cardiosys_kivy.py](cardiosys_kivy.py). It has the
same workflow, data and event log as the other builds (`%TEMP%\cardiosys\kivy-events.jsonl`).
It is a synthetic test target for winrpa, not medical software.

## Install

Kivy goes in its own virtual environment, so it doesn't touch the system Python:

```powershell
py -3.14 -m venv "$env:USERPROFILE\winrpa-tools\kivy-venv"
```

```powershell
& "$env:USERPROFILE\winrpa-tools\kivy-venv\Scripts\python.exe" -m pip install kivy==2.3.2
```

The tests used Python 3.14.7 (x64) with **Kivy 2.3.2** and the wheels pip picked for it:
kivy-deps.sdl2 0.8.1, kivy-deps.glew 0.3.2 and kivy-deps.angle 0.5.0 (angle is only required
on Python 3.14 and later), plus Kivy-Garden 0.1.5, docutils, pygments, requests, filetype and
pywin32 312. The runner looks for `pythonw.exe` in that venv; set `CIS_PYTHONW_KIVY` to use
another one.

```powershell
& "$env:USERPROFILE\winrpa-tools\kivy-venv\Scripts\pythonw.exe" stress\kivy\cardiosys_kivy.py --chaos 0.2 --seed 11 --fast
```

Options: `--chaos`, `--seed`, `--fast`, `--rows` (default 2000) and `--data`. At start the app
writes `home_button.png` (the icon it shows) and `home_icon.png` (the template the adapter
looks for) next to itself; both are committed.

## What the app shows the robot

- **Process `pythonw.exe`, one window of class `SDL_app`.** Titles are "CardioSys — Sign in",
  then "CardioSys — Kivy". The splash, popups and the Save As dialog are all drawn inside that
  one window.
- **No UIA below the title bar.** Kivy draws everything with OpenGL (GLEW backend on this
  machine) and has no accessibility layer. `rpa_inspect_tree()` finds the window, its title bar
  and the three caption buttons, and nothing else.
- **Inputs show their hint text in grey, inside the box** ("User name", "Password",
  "CP-YYYY-NNNN"). The password box shows bullets.
- **Ctrl chords need scan codes.** SDL2 reads the hardware scan code of a key event. Ctrl+A and
  Ctrl+C sent as bare virtual keys do nothing, while unicode typing works. With
  `rpa_key_chord(..., use_scancode = TRUE)` both work.
- **The worklist is a RecycleView.** Only the rows on screen exist, so a far row is reached by
  searching (the app scrolls to it), never by reading the list.
- **Warnings are Kivy Popups** at random positions under `--chaos`, 380 dp wide, with the page
  dimmed behind them. Long prompts wrap: "CP-2026-0001_cath_report.pdf already exists. Replace
  it?" breaks between "already" and "exists".
- **The buttons are white text on Kivy's default grey.** Windows OCR reads them only when no
  brighter text shares the image it is given (see the REPORT section).
- **Home is an icon-only button** (24 × 24 px, drawn with nearest-neighbour filtering), found by
  the image template `home_icon.png`.
- **Escape doesn't close the app.** Kivy closes on Escape by default; this build turns that off
  (`exit_on_escape = 0`), as most apps do. Right-click multitouch dots are off too.

The adapter is the Dear PyGui one, [../R/dearpygui.R](../R/dearpygui.R), called with
`app = "kivy"`.
