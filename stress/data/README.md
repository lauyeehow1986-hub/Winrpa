# CardioSys synthetic data

Every name, MRN, date and value here is made up by `make_data.R` (seeded, so it is reproducible).
There is no real patient data.

- `procedures.csv` — 30 procedures read by all three apps. Written without quotes; no field
  contains a comma. `medications` is `;`-separated. A non-empty `missing_field` makes the app
  ask "Record not filled …"; `signed = N` makes it ask "Unsigned report …".
- `run_list.csv` — the procedure numbers a stress run loops over. `CP-2026-9999` does not exist,
  on purpose.

Test login for the apps: user `cardio1`, password `Test-1234` (test values only).
