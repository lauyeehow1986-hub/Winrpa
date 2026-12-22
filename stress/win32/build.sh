#!/usr/bin/env bash
# Builds cardiosys-win32.exe with the Rtools MinGW toolchain (no Visual Studio needed), and
# cardiosys-win32-admin.exe, the same program with a manifest that demands administrator rights.
set -euo pipefail
cd "$(dirname "$0")"
TC="${TC:-/c/rtools45/x86_64-w64-mingw32.static.posix/bin}"
export PATH="$TC:/c/rtools45/usr/bin:$PATH"
for v in "" .admin; do
  out="cardiosys-win32${v/./-}.exe"
  "$TC/windres.exe" "app$v.rc" -O coff -o "app$v.res"
  "$TC/g++.exe" -std=c++17 -O2 -Wall -municode -mwindows -static -o "$out" main.cpp "app$v.res" \
    -lcomctl32 -lcomdlg32 -lole32 -lshell32 -luuid -lgdi32
  echo "built $(pwd)/$out"
done
