# CardioSys through Remote Desktop (task 27)

The Electron (Linux build) and Tkinter builds of CardioSys run inside an **xrdp** session in the
WSL Ubuntu distro. The runner drives them through **mstsc** on the Windows desktop, so all
winrpa can reach is pixels: one `TscShellContainerClass` window, no UI Automation elements for
the app, and no app process on Windows.

```
Rscript stress/run_stress.R rdp-electron 9 --chaos 0.2 --seed 27
Rscript stress/run_stress.R rdp-tk 9 --chaos 0.2 --seed 27
```

## One-time setup (in the distro, as root)

```sh
apt-get install -y xrdp xorgxrdp xfce4 dbus-x11 python3-tk nodejs npm libnss3 libasound2t64
```

As the user, `~/.xsession` (the session xrdp starts):

```sh
# xrdp session: draw on the xrdp X server, not on WSLg's Wayland display.
unset WAYLAND_DISPLAY
export XDG_SESSION_TYPE=x11 GDK_BACKEND=x11
exec xfce4-session
```

WSLg sets `WAYLAND_DISPLAY` in every WSL process. Without the `unset`, GTK programs in the xrdp
session (xfwm4, xfdesktop, xfce4-panel) open on WSLg instead: the panel shows up as a window on
the Windows desktop and the xrdp session has no window manager. `rdp/app.sh` unsets it for the
apps too. If the session is already running without a window manager, start one in it:
`DISPLAY=:10 setsid xfwm4 &`.

In `/etc/xrdp/xrdp.ini`, under `[Globals]`, set `port=tcp://127.0.0.1:3390`. That makes xrdp
listen on loopback only, and not on 3389, which Windows' own RDP server may use. Leave the
other `port=` lines in the session sections as they are.

Electron, as the user, outside the repo:

```sh
mkdir -p ~/winrpa-rdp && cd ~/winrpa-rdp && npm install electron
```

(The app runs as `electron --no-sandbox --disable-gpu stress/electron`: xrdp's Xorg has no GPU,
and the Chromium sandbox needs user namespaces that WSL does not give.)

## Each session

1. `rdp/prepare.sh` (as root; the adapter runs it) starts xrdp if it has stopped. It also
   remounts `/tmp/.X11-unix` read-write, because WSLg mounts it read-only and xrdp's Xorg must
   make its socket there.
2. Keep one `wsl.exe` client attached. When the last one exits, the distro shuts down a few
   seconds later, and the xrdp session goes with it. The adapter starts `sleep 86399` in the
   distro if nothing like it is running.
3. Connect with `mstsc /v:localhost:3390 /w:1440 /h:900`. Do not use an .rdp file: Windows then
   asks whether to trust the file's publisher. **You** must:
   - accept mstsc's certificate warning for localhost:3390 (xrdp's self-signed certificate), and
   - type your WSL password at the xrdp login screen.
   The runner never answers either one. It waits (`options(cis.rdp_login_wait = 600)` seconds)
   until `rdp/app.sh display` shows a session.
4. The adapter starts the app with `rdp/app.sh start electron|tk --chaos ... --seed ...` and stops
   it again at the end. mstsc and the session are left open for the next run. `app.sh start`
   returns only once `setsid` has made the app its own session leader: WSL ends the process
   session of a `wsl.exe` call when the call returns, and an app still in it dies with it.

## What is tested

- **X-pass.** `rpa_wait_find()` and `rpa_find()` under the mstsc window must stop with class
  `winrpa_remote_session` ("remote session: pixels only") within 5 s, not time out.
- **F-pass, from pixels.**
  - Text is read by OCR of the mstsc window.
  - Clicks go to points inside that window; each click is checked to be inside it and the
    window to be shown.
  - Keys are sent as scan codes, because mstsc forwards key events by scan code.
  - Each typed value is read back: through the session clipboard while it answers, otherwise
    by OCR of the field. OCR reads `1`, `l`, `I` and `|` alike and `O` as `0`, so the OCR
    read-back folds those before comparing. A value longer than 16 characters (the save path,
    which scrolls in its field) passes when OCR reads a word of at least 16 characters that
    is part of it. xrdp's clipboard channel worked at the first
    login and then stuck in both directions (paste gave a stale value, copy did not reach
    Windows) while `xrdp-chansrv` kept running. The adapter tests it at sign-in and stops
    asking it at the first empty copy; the report says which.
  - Each step is checked on screen, and the record's values on screen are compared with
    `data/procedures.csv`.
  - Prompts drawn in the session are answered by OCR: the in-page modal, GTK's and Tk's message
    boxes, and Tk's own "already exists" prompt.
  - Every failed attempt leaves a screenshot and an OCR dump.
- **Disturbances.** `options(cis.rdp_disturb_every = 6)` sets how often they happen; 0 turns
  them off.
  - Row 6k+3: mstsc is minimised right after the Haemodynamics tab click. A minimised RDP window
    stops drawing, so the step's check restores it and waits for the session to paint.
  - Row 6k: mstsc is restored to its 800x600 window before the search. mstsc draws the
    1440x900 session 1:1, so most of it is then hidden behind scroll bars; the next step must
    see the window is too small and maximise it again.
  - Each disturbance goes to `disturbances.csv`, with the seconds until it was healed.
  - The spec also asks for a change of session resolution mid-run. That cannot be done here:
    xrdp's output `rdp0` has one mode (`xrandr --fb` fails with BadMatch), and mstsc started from
    the command line sends no dynamic resize when its window changes size. Only a reconnect
    at another size changes it, and a reconnect needs the user's password.
- **Dropped session.** mstsc's own dialog (a `#32770` "Remote Desktop Connection") is a native
  dialog of the mstsc process, which the runner's dialog guard refuses to answer. The run then
  stops and names it.
- **Event log.** The app logs to `/tmp/cardiosys/<app>-events.jsonl` in the distro. The runner
  reads it over `\\wsl.localhost\Ubuntu\...`. The WSL clock must be within 1.5 s of Windows;
  `wsl --shutdown` resyncs it.
