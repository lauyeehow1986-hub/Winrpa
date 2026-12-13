# CardioSys — Flutter build

The CardioSys stress target (see `../DESIGN.md`) written in Flutter for Windows. All patient
data is synthetic; this is a test target for winrpa, not medical software.

- `lib/main.dart`: the whole app (sign-in, splash, search, record tabs with a `CustomPaint` ECG
  strip, in-canvas `showDialog` prompts, the hand-written PDF, the JSON-lines event log).
- `windows/runner/flutter_window.cpp`: the `cardiosys/native` method channel. `setTitle`
  retitles the one window (Sign in, Loading, Flutter); `saveAs` opens the Windows shell Save As
  dialog (IFileSaveDialog, title "Save report as").

No package from pub.dev is used, so the app builds offline.

## Build

```
flutter pub get --offline
flutter build windows --release
```

The exe lands in `build\windows\x64\runner\Release\cardiosys_flutter.exe`. It finds
`stress\data\procedures.csv` by walking up from its own folder.

## Switches

`--chaos <0..1>`, `--seed <n>`, `--fast`, `--data <csv>`, and `--no-ids`, which drops every
`Semantics(identifier:)` and the tooltips on the icon-only toolbar buttons, so Home has no name.
