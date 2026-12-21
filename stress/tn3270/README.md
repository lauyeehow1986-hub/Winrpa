# CardioSys on a 3270 green screen (task 30)

`cardiosys_3270.py` is CardioSys as a mainframe-style **TN3270 host**: Python standard library
only, listening on **127.0.0.1 only** (default port 3270), one session at a time. It speaks
enough of TN3270 for the x3270 family of emulators: terminal-type, EOR and binary negotiation,
Erase/Write with a WCC, start-field/set-buffer-address/insert-cursor orders, 12-bit buffer
addresses, protected and unprotected fields, a non-display password field, and inbound AID
records (Enter, PF1-PF24, Clear, PA1-PA3).

| kind | emulator | what winrpa reaches |
|---|---|---|
| `tn3270-s3270` | s3270 (x3270 4.5ga6, scripting emulator, no window) | its stdin/stdout: actions in, the 24x80 screen buffer out |
| `tn3270-wc3270` | wc3270 (x3270 4.5ga6, Windows console emulator) | the console window's text through UIA TextPattern, keyboard input |

```
Rscript stress/run_stress.R tn3270-s3270 9 --direct --chaos 0.2 --seed 30
Rscript stress/run_stress.R tn3270-wc3270 9 --direct --chaos 0.2 --seed 30
```

The wc3270 kind types with the real keyboard into a console window: leave the keyboard and mouse
alone while it runs. It stops (`cis_tn3270_focus_lost`) if the console loses the focus.

The adapter is `tn3270_adapter(root, backend)` in `R/tn3270.R`.

## The workflow on a 3270 screen

| CardioSys step | on the 3270 host |
|---|---|
| sign in | User ID and Password fields (the password is non-display), Enter; a splash keeps the keyboard locked for 2-6 s |
| search | `Procedure no. . .` field, Enter; the result row has a one-character `Sel` field |
| open | `O` in `Sel`, Enter (PF4 does the same) |
| tabs | PF5 Summary, PF6 Procedure, PF7 Haemodynamics, PF8 Medications, PF9 Reports |
| export | PF10 on the Reports tab opens a `Save report as` panel with a path field |
| home | PF3 |
| warnings | a box drawn over rows 17-21: Y/N in a one-character reply field and Enter, or Enter alone |

The warnings are those of every other CardioSys build: no procedure found, record not filled
(Medications to Reports with a missing field), unsigned report (export a draft copy?), session
will expire (chaos), file already exists, could not write. While a box is up the host takes
only Enter (`Answer the message first.`) and only Y/YES/N/NO in the reply (`Reply Y or N.`).

## How the s3270 adapter works

- R starts `s3270 -model 3278-2 -utf8` with processx and writes one action per line to its
  stdin. The reply is `data:` lines, a status line and `ok` or `error`. No script port and no
  HTTP port are opened, so nothing listens apart from the host itself.
- Input fields are found from the buffer (`ReadBuffer(Ascii)`): the first unprotected field after
  a label on the screen. The robot moves the cursor there, `EraseEOF()`, `String("...")`, and
  reads the field back from the buffer before pressing any AID key; it retypes once if the
  field differs. The password is checked by length and cursor position only.
- After every AID key it waits for the keyboard to unlock (`Wait(n,Unlock)`).
- After each step the record's values are read back from the screen (`Ascii()`).
- A failed step saves the screen as text and as the emulator's HTML rendering (`PrintText`).
- Errors are classed (`cis_tn3270_*`): emulator gone or silent, disconnected, keyboard still
  locked, no field after a label, read-back mismatch, wrong screen, connect failed.
- A closed connection or a vanished emulator is also a `cis_session_lost`. The runner
  (`cis_do_one` in `R/common.R`) stops the whole run on that class instead of failing every later
  row, and `cis_until` passes it straight up instead of waiting out its timeout.

## How the wc3270 adapter works

- wc3270 is started in a console window of its own (`cmd /c start "" conhost.exe wc3270.exe
  -model 3278-2 -title ... 127.0.0.1 3270`). The window belongs to conhost, and wc3270.exe is its
  child process.
- The console's `Text Area` TextPattern returns the whole buffer as one run of text, 27 rows of
  80: the wc3270 menu bar, a blank row, the 24 screen rows and the OIA (status line). The OIA
  shows the keyboard lock (`X`) and the cursor as `rrr/ccc`, 1-based.
- Input fields are reached with Tab: the robot records the Tab stops from the cursor in the OIA,
  takes the first stop after the label, erases with Shift+End (EraseEOF), types with Unicode key
  events and reads the field back from the screen. The password is checked by cursor position
  only, and must not appear on the screen.
- Enter and F1-F12 (PF1-PF12) are the AID keys. Before every key the robot checks that UIA
  reports the keyboard focus in the wc3270 console, and stops (`cis_tn3270_focus_lost`) if it
  is not.
- A failed step saves the screen text and a screenshot of the console window.

## Results

### s3270 (S-pass)

`run_stress.R tn3270-s3270 9 --direct --chaos 0.2 --seed 30`: 108 rows, **99 ok**, 9 not found
(CP-2026-9999 in every round, as designed), 0 failed. Mean 2.6 s, max 3.4 s per procedure;
sign-in 5.5 s including the splash. 0 retried steps, 0 log mismatches, 99 valid PDFs; S-pass
verdict **pass**. 5,227 screen reads, 507 field read-backs and 594 record read-backs.

316 warnings answered: file already exists 91, no procedure found 9, record not filled 81
(Access site 27, Contrast volume 36, Fluoroscopy 18), session will expire 108, unsigned report 27.

### wc3270 (S-pass, real keyboard input)

`run_stress.R tn3270-wc3270 9 --direct --chaos 0.2 --seed 30`: 108 rows, **99 ok**, 9 not
found (CP-2026-9999), 0 failed. Mean 6.9 s, max 11.1 s per procedure; sign-in 7.4 s. 0 retried
steps, 0 log mismatches, 99 valid PDFs; S-pass verdict **pass**. 11,806 console reads, 507 field
read-backs and 594 record read-backs. The same 316 warnings as the s3270 run (same seed).

Two bugs were found on the way, both in this adapter:
- The screen was one row out at first: the console has a blank row under the menu bar, so the
  screen is rows 3-26 of the text, not 2-25. The dry run (no input) showed it: the OIA put the
  cursor on row 6, where the screen read showed `User ID` on row 7.
- The file-name read-back failed while the field showed the right path: `formatC(width = -80)`
  padded these 80-character rows to 85-88, so every position after the first row was shifted.
  The row padding is now `substr()`.

### X-pass (wc3270)

Watched first with no input: with the host killed, wc3270 exited 0.29 s later and its console
window closed with it. So when wc3270 has gone, the adapter tries one connection to the host
(1 s timeout): refused gives `cis_tn3270_disconnected`, accepted gives `cis_tn3270_emulator_gone`.
The answer is kept for the rest of the step, so its retries fail at once. With no input, a read
failed 1.32 s after the host was killed and 0.04 s after wc3270 was killed, each with its class.

Then with the keyboard: `tn3270-wc3270 1 --direct --chaos 0 --seed 1 --limit 6`, the host killed
with `Stop-Process` after the second row, timed as for s3270 below (from just before the
`Stop-Process` call, so it includes starting PowerShell):

| run | stopped after | class |
|---|---|---|
| 1 | 2.67 s | `cis_tn3270_disconnected`, `cis_session_lost` |
| 2 | 2.56 s | `cis_tn3270_disconnected`, `cis_session_lost` |

Two earlier runs, before the answer was kept, stopped with the same class but took 8.7 s and
6.2 s: each of the step's 3 attempts tried the connection again. In one of them the first attempt
read the console as wc3270 was closing and failed with "no cursor position in the status line";
console text that is not the 3270 screen now looks again for 0.4 s for an exited wc3270 before it
fails. That case did not come up in the two runs after the change.

### X-pass (s3270)

The host or s3270 was killed with `Stop-Process` after the second row, and the time to the
`RUN ABORTED` line was measured by polling the run log:

| killed | stopped after | class |
|---|---|---|
| host (search step) | 0.99 s | `cis_tn3270_disconnected`, `cis_session_lost` |
| host (Medications tab) | 0.99 s | `cis_tn3270_disconnected`, `cis_session_lost` |
| s3270 (search step) | 0.93 s | `cis_tn3270_emulator_gone`, `cis_session_lost` |

Before the `cis_session_lost` change, the first try went on to fail each later row in turn, and
the second took 11 s: the disconnect was raised inside a step's check, and `cis_until` treated it
as "not yet" until its 10 s timeout.

### MVS/CE (realism check): not run

The `mainframed767/mvsce` image was pulled into Docker Engine in WSL and started with only its
3270 port published, on 127.0.0.1:3271. Hercules exited at start with `Illegal instruction (core
dumped)` (container exit code 132), and `hercules --version` in a throwaway container from the
same image does the same. The WSL kernel log names the fault: `trap invalid opcode ... in
libhercu.so`, at the bytes `62 f2 fd 08 7c c0`, which `objdump` decodes as
`vpbroadcastq %rax,%xmm0`. That is an EVEX-encoded (AVX-512) instruction, and this CPU (Intel
Core i7-13650HX) reports no AVX-512 flags in `/proc/cpuinfo`. So this build of Hercules cannot
run here, and the TSO sign-in with the documented default users was not tried.
(TK4- was not used: its download host did not resolve.)

## Tools

x3270 4.5ga6, the no-install 64-bit zip from SourceForge (SHA-256 checked), unzipped to
`%USERPROFILE%\winrpa-tools\x3270` (override with `CIS_X3270`). All eight executables carry a
valid Authenticode signature (Paul Mattes). The Python is `C:/Python314/python.exe` unless
`CIS_PYTHON3270` names another; the host needs nothing outside the standard library and
`../pyside/cis_data.py`.

The host logs to `%TEMP%\cardiosys\tn3270-events.jsonl`, like every other build.
