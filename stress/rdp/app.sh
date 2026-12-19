#!/bin/sh
# Start or stop a CardioSys build inside the user's xrdp session (run as that user, not root):
#   app.sh display                        the X display of the xrdp session, e.g. :10
#   app.sh screen                         that display's size in pixels, e.g. "1440 900"
#   app.sh start electron|tk [args...]    start the app there; prints "pid <n> display :N"
#   app.sh stop electron|tk               end the app this script last started (and its children)
#
# The session is the one xrdp made for this user when mstsc logged in. With several, the newest
# Xorg is taken. WSLg's own display (:0) is never used: that would draw the app through WSLg's
# RemoteApp windows on the Windows desktop instead of inside mstsc.
set -e
here=$(cd "$(dirname "$0")" && pwd)
stress=$(dirname "$here")
mkdir -p /tmp/cardiosys

session_display() {
  # Xorg processes started by xrdp for this user: "Xorg :N ... -config xrdp/xorg.conf".
  ps -u "$(id -u)" -o args= --sort=start_time 2>/dev/null |
    grep 'Xorg :[0-9]* .*xrdp/xorg.conf' | grep -v grep | tail -n 1 |
    sed 's/.*Xorg \(:[0-9]*\) .*/\1/'
}

need_display() {
  d=$(session_display)
  if [ -z "$d" ]; then echo "no xrdp session for $(id -un): log in through mstsc first" >&2; exit 3; fi
  export DISPLAY="$d" XAUTHORITY="$HOME/.Xauthority"
  # WSLg sets WAYLAND_DISPLAY in every WSL process; with it, GTK (Electron's dialogs) would draw
  # on WSLg's Wayland desktop, i.e. as a window on the Windows desktop, not in the xrdp session.
  unset WAYLAND_DISPLAY
  export GDK_BACKEND=x11 XDG_SESSION_TYPE=x11
}

stop_app() {
  f="/tmp/cardiosys/$1.pid"
  [ -f "$f" ] || return 0
  pid=$(cat "$f")
  rm -f "$f"
  # setsid made the app a session leader: end its whole process group.
  if kill -0 "$pid" 2>/dev/null; then
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
    sleep 1
    kill -KILL -- "-$pid" 2>/dev/null || true
    echo "stopped $1 (pid $pid)"
  fi
}

case "$1" in
  display)
    session_display
    ;;
  screen)
    need_display
    python3 -c 'import tkinter; r = tkinter.Tk(); print(r.winfo_screenwidth(), r.winfo_screenheight())'
    ;;
  start)
    app=$2; shift 2
    need_display
    stop_app "$app"   # one left by a run that did not finish
    case "$app" in
      electron)
        # --no-sandbox: chrome-sandbox is not setuid here, and Ubuntu restricts unprivileged user
        # namespaces. --disable-gpu: Xorg in xrdp has no GPU, and the GPU process fails without it.
        exe="$HOME/winrpa-rdp/node_modules/electron/dist/electron"
        set -- "$exe" --no-sandbox --disable-gpu "$stress/electron" "$@" ;;
      tk)
        set -- python3 "$stress/tk/cardiosys_tk.py" "$@" ;;
      *) echo "unknown app: $app" >&2; exit 2 ;;
    esac
    # TEMP: cis_data.py (Tk) logs to $TEMP/cardiosys; Electron logs to os.tmpdir(), /tmp here.
    # WSL ends the processes of a wsl.exe call's session when the call returns, so wait until the
    # app has left it (setsid has run: the app leads its own session) before returning.
    TEMP=/tmp setsid nohup "$@" >"/tmp/cardiosys/$app-stdout.log" 2>&1 </dev/null &
    pid=$!
    echo "$pid" >"/tmp/cardiosys/$app.pid"
    n=0
    while [ "$(ps -o sid= -p "$pid" 2>/dev/null | tr -d ' ')" != "$pid" ]; do
      n=$((n + 1))
      if [ $n -gt 50 ] || ! kill -0 "$pid" 2>/dev/null; then
        echo "the app did not start; its output:" >&2; cat "/tmp/cardiosys/$app-stdout.log" >&2; exit 4
      fi
      sleep 0.1
    done
    sleep 1
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "the app exited at start; its output:" >&2; cat "/tmp/cardiosys/$app-stdout.log" >&2; exit 4
    fi
    echo "pid $pid display $DISPLAY"
    ;;
  stop)
    stop_app "$2"
    ;;
  *)
    echo "usage: app.sh display | screen | start electron|tk [args] | stop electron|tk" >&2; exit 2 ;;
esac
