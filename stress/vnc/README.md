# CardioSys through VNC: TigerVNC, noVNC and Guacamole (task 28)

The Tkinter and Electron (Linux build) versions of CardioSys run in a **TigerVNC** X server
(`Xtigervnc :5`) in the WSL Ubuntu distro. The runner reaches that session through three
clients, one after the other:

| kind | client on Windows | what winrpa can reach |
|---|---|---|
| `vnc-tk`, `vnc-electron` | TigerVNC viewer (`vncviewer64-<version>.exe`) | one viewer window, pixels |
| `novnc-tk`, `novnc-electron` | noVNC 1.6 + websockify, in Chrome | a web page with one `<canvas>` |
| `guac-tk`, `guac-electron` | Apache Guacamole 1.6.0 (guacd + web app in Docker), in Chrome | a web page with one `<canvas>` |

```
Rscript stress/run_stress.R vnc-tk 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R novnc-tk 9 --chaos 0.2 --seed 28
Rscript stress/run_stress.R guac-tk 9 --chaos 0.2 --seed 28
```

The adapter is `rdp_adapter(root, app, client)` in `R/rdp.R`, shared with task 27 (mstsc).
Only the parts below differ: how the session is set up, how the client is started, and the
window that OCR reads. Everything after sign-in is the same OCR, clicks and scan-code keys.

Everything listens on **127.0.0.1 only**, and nothing changes the firewall:

| port | what | password |
|---|---|---|
| 5901 | Xtigervnc (`-localhost=1 -interface 127.0.0.1`, VncAuth) | the VNC password |
| 6080 | websockify serving noVNC | (the VNC password, typed into noVNC) |
| 4822 | guacd (`-b 127.0.0.1`) | none (loopback only) |
| 8080 | Guacamole's Tomcat (`<Connector address="127.0.0.1">`) | user `cardio`, the same password |

## One-time setup

In the distro, as root:

```sh
apt-get install -y tigervnc-standalone-server tigervnc-tools novnc websockify docker.io python3-tk
docker pull guacamole/guacd:1.6.0
docker pull guacamole/guacamole:1.6.0
```

Use Docker Engine in the distro (`docker.io`), not Docker Desktop. The Electron build is the
one task 27 installed in `~/winrpa-rdp` (see `../rdp/README.md`).

On Windows, the TigerVNC viewer is the single signed exe from the TigerVNC release
(`vncviewer64-1.16.2.exe`); there is no installer. Tell the runner where it is:

```powershell
$env:CIS_VNCVIEWER = "C:\path\to\vncviewer64-1.16.2.exe"
```

winrpa knows the viewer by its versioned name too, so a selector search under its window stops
with `winrpa_remote_session` (`rpa_remote_client()`, `R/remote.R`).

## The password

`vnc/vnc.sh` makes one random 8-character password the first time it is needed and keeps it
in `$CIS_VNC_DIR/secret`. Set `CIS_VNC_DIR` to a folder **outside the repo** (the adapter's
default is `%TEMP%\cardiosys\vnc`). The same folder holds:

- `passwd`, the obfuscated VNC password file that `Xtigervnc -PasswordFile` and the viewer's
  `-passwd` read, so nothing is typed for the viewer;
- `guac-home/`, Guacamole's `user-mapping.xml` (user `cardio`, one VNC connection) and
  `guacamole.properties`;
- `600-bind-loopback.sh`, mounted into the Guacamole container, which binds Tomcat to
  127.0.0.1.

For noVNC and Guacamole the runner types the password into the page's own sign-in input over
CDP (`rpa_web_type(secret = TRUE)`). It is never put in a URL.

## Each run

The adapter does all of this:

1. `vnc.sh prepare` (root): remounts `/tmp/.X11-unix` read-write (WSLg mounts it read-only)
   and starts Docker if it has stopped.
2. `vnc.sh server start`: `Xtigervnc :5` at 1280x800, `xfwm4 --compositor=off` as its window
   manager, and `vncconfig -nowin`, which carries the clipboard between the X selections and
   the VNC clients. It is left running if already up.
3. `novnc` only: `vnc.sh novnc start` (websockify on 6080).
   `guac` only: `vnc.sh guac start` (root), if the containers are not up. The containers use
   host networking, so guacd reaches 127.0.0.1:5901. Two fixes are needed for that to work:
   - guacd's `-b 127.0.0.1` binds it to loopback;
   - `CATALINA_OPTS=-Djava.net.preferIPv4Stack=true` gives Tomcat an IPv4 socket. WSL forwards
     `127.0.0.1` listeners to Windows, but not Java's default `[::ffff:127.0.0.1]` one.

   The connection has `disable-display-resize` set. Without it, Guacamole resized the X
   desktop to Chrome's page area (it was 984x605 after one connection), and every client
   after that saw the smaller desktop. A VNC server that was resized must be restarted
   (`vnc.sh server stop`, then `start`). The adapter reuses running containers, so recreate
   them (`vnc.sh guac start`) after changing `vnc.sh`'s user mapping.
4. `vnc.sh app start tk|electron --chaos ... --seed ...` starts the app on `:5`.
5. The client:
   - `vncviewer`: `vncviewer64-….exe -passwd <file> -RemoteResize=0 127.0.0.1::5901`.
   - `novnc`: Chrome (its own profile under the R session's temp folder, password saving
     off) at `http://127.0.0.1:6080/vnc.html?autoconnect=1&resize=off&reconnect=0`. The
     password goes into `#noVNC_password_input`.
   - `guac`: Chrome at `http://127.0.0.1:8080/guacamole/`. It signs in as `cardio`, and the
     only connection opens by itself.

   Each sign-in input's length is read back before the form is sent (never its value), and
   the web client's own status line is watched, so a refused password stops the run at once.
   - Guacamole: the first click on Login often sends no sign-in request, although both
     fields are filled and the button is enabled and on top. Focus stays in the password
     field afterwards, as if the click never reached the button. On a just-started container
     a probe saw no request 30 s after the click. Enter in the password field sends the same
     form. So the runner clicks, waits up to 2 s for the request, presses Enter, and so on for
     4 tries; if none sends it saves a page screenshot (`guac_login_<time>.png`) and stops. In
     one start a click, Enter and a click all failed (when the runner stopped after 3 tries).
     The cause was not found.
   - noVNC: two starts (a Tk run and an Electron trial) timed out waiting for the password
     dialog, also after a reload. The DOM had it open, but its fade-in had not finished (the
     Send button still hidden, noVNC's transition layer on top). The Electron start also
     recorded `document.visibilityState` "hidden"; the Tk one came before that check.
     Covering Chrome's window with another window reproduces it: Chrome marks a covered page
     hidden, and the fade-in stops until it is shown again. Chrome is now started with
     `--disable-backgrounding-occluded-windows`, which keeps the page visible under a cover;
     with it the dialog opened in the same test. On a failure the runner still prints the
     dialog's state, saves `novnc_signin_<time>.png` and reloads the page once.
   Chrome is started with `--deny-permission-prompts`: Guacamole asks to read the clipboard,
   and Chrome's bubble for that covered the top of the page while the run waited for the
   app's home screen.

   The run waits until the page shows the session at its size (1280x800): noVNC's canvas, or
   for Guacamole the size its display elements carry. Guacamole draws into canvases rounded
   up to 64-pixel tiles (1280x832 here), so its canvas never matches.
6. At the end the app is stopped, and the viewer or Chrome is closed. The VNC server, noVNC and
   the containers stay up for the next run.

To stop everything:

```sh
sh stress/vnc/vnc.sh novnc stop
sh stress/vnc/vnc.sh server stop
sudo sh stress/vnc/vnc.sh guac stop      # removes the cis-guacd and cis-guac containers
```

## What is tested

- **TigerVNC viewer, X-pass.** `rpa_wait_find()` and `rpa_find()` under the viewer window must
  stop with `winrpa_remote_session` within 5 s, as under mstsc.
- **noVNC and Guacamole, the canvas case.**
  - Over CDP, the run records what a selector-based script sees in the page: its elements and
    inputs, its text, and its canvases. The app's text must not be in the DOM.
  - UI Automation finds Chrome's document, not the app. winrpa does not know such a page is a
    remote session, so a selector search there waits out its timeout. The report records this
    (`xpass.csv`, and the page in `page_dom.csv`); it is not counted as an X-pass, and only
    the F-pass applies to these clients.
- **F-pass, from pixels (all three clients).**
  - OCR reads the viewer window, or Chrome's page area, without the tab strip and address bar.
    The installed Chrome has no `Chrome_RenderWidgetHostHWND`. UI Automation shows the page area
    as a child Pane of the window's own class, `Chrome_WidgetWin_1`. The adapter types into that
    Pane too, not the whole window.
  - Guacamole scales the session to fit the page, up as well as down. In a maximised window it
    drew the 1280x800 session at 1.18, and OCR at scale 2 no longer read the Search button
    (it did at scale 1). Turning on lossless encoding (`force-lossless`) changed nothing. So
    Guacamole's Chrome window is opened with a page area of exactly the session's size
    (1296x895 here) and never maximised. The run reads Guacamole's scale back after
    connecting and stops unless it is 1.
  - Through the TigerVNC viewer (session drawn 1:1), OCR at scale 2 has missed words on
    screen:
    - the home screen's Search button at sign-in, so the "Procedure no." label also counts
      as proof of the home screen;
    - the Yes button of Tk's "already exists" prompt, poll after poll, while it read the
      prompt and its No button. At scale 1 it read Yes. So when a prompt's answer button is
      not read, the adapter reads the screen once more at scale 1.

    Before that fix, a 9-round run failed in row 1: no PDF was saved, and after home's Escape
    the screenshot showed Tk's Save dialog open with the name typed and no prompt. That fits
    an unanswered prompt closed by the Escape (in Tk's `msgbox.tcl`, Escape on a yes/no box
    invokes No), but no screenshot was taken while the prompt was up. Later Escapes did not
    close the Save dialog, so the home step now clicks its Cancel button if Escape leaves it
    open.
  - Clicks are checked to land inside that area.
  - Keys are sent as scan codes.
  - Each typed value is read back through the session clipboard if it reaches Windows,
    otherwise by OCR of the field (the sign-in step tests which one works).
    `CIS_RDP_CLIPBOARD=0` skips the clipboard and reads back by OCR from the start.
    - Through the viewer the clipboard read-back worked for the first 70 rows of a 9-round
      run, then stopped answering. After that, in rounds 7 to 9, CP-2026-0017 failed each
      time: its report path, typed into Tk's Save dialog, was not read back. With
      `CIS_RDP_CLIPBOARD=0` it failed in round 1 as well. Its screenshot showed the path's
      end in the File name entry, but OCR at scale 2 read only "pdll" of it; at scale 1 it
      read "-tk/CP-2026-0017 cath report.pdfi". So the OCR read-back reads once more at
      scale 1 when scale 2 does not show the value.
    - OCR read the user ID `cardio1` as "cardioll". The screenshot showed Tk's text caret
      right after the "1". So one extra bar at the end of a word (folded to "1") is
      accepted when the rest is the typed value, or, for a value of 16 characters or more,
      the end of it. A wrong value with a bar after it is still refused.
    - With both changes, one viewer round with the clipboard off had 11 ok, 1 not found and
      0 failed.
  - Tk's "already exists" prompt is answered Yes only if the text before "already exists"
    names this row's report, compared without spaces, underscores and quotes. Earlier the
    check looked for "cath" anywhere in the read. In a noVNC run OCR read the prompt's name
    as "CP-2026-0005 cat h_report.pdf"; the "cath" it had matched before was in the Save
    dialog behind the prompt. The check refused the prompt and 3 rows failed, and a read
    during one failed row's cleanup matched the dialog's "cath" and clicked Yes, so the app
    saved reports the runner had marked failed (2 log mismatches).
  - The Electron build's GTK Save dialog lists the folder's files that match the typed name
    under its Name box. A 9-round Guacamole run had the reports from a 1-round trial in the
    folder. Row 1 saved; then 9 of the next 10 found rows failed: the Save dialog stayed open
    after Enter and the PDF timed out. A failed row's screenshot shows that list open under
    the Name box. Pressing Enter again, after reading the name back, failed in 10 of 11 rows
    of a 1-round run, and the list was still open in a failed row's screenshot. In the
    trials, with no file of that name in the folder, Enter saved every time. So for the Electron build the runner removes
    its own earlier copy of the row's report before opening the dialog; a 1-round Guacamole
    trial with all 11 old reports in the folder then saved 11 of 11.
  - Every step is checked on screen, and the record's values are compared with
    `data/procedures.csv`.
  - Every failed attempt leaves a screenshot and an OCR dump. So does a row that fails
    outside a step's retry loop (e.g. in the Save step), in `steps/<proc>_row_failed_*`.
- **Disturbances**, as in task 27: `options(cis.rdp_disturb_every = 6)`.
  - Row 6k+3: the client window is minimised right after the Haemodynamics tab click.
  - Row 6k: the window is restored to its small start size (viewer 900x600, Chrome 1000x700),
    which no longer shows the whole 1280x800 session. The viewer and noVNC then scroll, and
    the next step must see this and maximise the window again. Guacamole skips this one:
    its window is never maximised, so restoring it shrinks nothing.
- **Event log.** The app logs to `/tmp/cardiosys/<app>-events.jsonl`. The runner reads it over
  `\\wsl.localhost\Ubuntu\...`. The WSL clock must be within 1.5 s of Windows.

## Results

The 9-round results for all three clients are in `../REPORT.md` ("VNC: TigerVNC viewer, noVNC
and Guacamole to Xtigervnc in WSL").
