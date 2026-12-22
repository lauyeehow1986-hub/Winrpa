# UIPI: an app that runs as administrator

Windows does not let an ordinary program send input to a program that runs as administrator
(User Interface Privilege Isolation). `SendInput` reports no error when that happens, so a script
could go on as if it had typed. winrpa compares the two integrity levels first and stops with
class `winrpa_uipi`; `rpa_launch()` stops with `winrpa_elevation_required` when the program
itself asks for administrator rights.

| File | Runs as | What it does |
|---|---|---|
| `run_uipi.ps1` | you | starts both halves |
| `run_elevated.ps1` | administrator | runs `elevated_side.R`, then the full stress run of both apps |
| `elevated_side.R` | administrator | starts each app, brings it to the front, reads back what reached it |
| `xpass.R` | you | tries every kind of winrpa action on the app, then the same input past winrpa's check |

The two R sessions take turns through small files in `stress/out/uipi/<run>/`.

## Build

```
stress/win32/build.sh                                    # also builds cardiosys-win32-admin.exe
dotnet build stress/wpf/CardioSysWpf.csproj -c Release -p:Admin=true   # CardioSysWpfAdmin.exe
```

Both are the ordinary apps with a `requireAdministrator` manifest.

## Run

```powershell
$env:R_LIBS = "<library with the winrpa build under test>"
stress\uipi\run_uipi.ps1 -Control     # ordinary builds, no prompt
stress\uipi\run_uipi.ps1              # Windows asks once for administrator rights
```

`-Apps wpf-admin` gives the full stress run to one app only, `-Rounds 0` leaves it out, and
`-Fast` uses the apps' short delays.

Both use the mouse and keyboard. Put a file named `stop` in the run's folder to skip the parts
that have not started: an ordinary session cannot end an administrator's process.

- **X-pass:** every `winrpa` line in `xpass.csv` has class `winrpa_uipi` and took at most 5 s.
- **S-pass:** an R session that runs as administrator completes the normal stress run of both
  apps (`win32-admin`, `wpf-admin`), Save As dialog included.
- **Control:** the same raw input reaches the ordinary builds. Without this, "nothing arrived"
  could also mean that the test sent nothing.

A program signed for `uiAccess` may send input to administrator windows. winrpa does not support
that: it needs a code-signing certificate and an install under Program Files.
