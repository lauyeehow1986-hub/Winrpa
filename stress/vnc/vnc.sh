#!/bin/sh
# The VNC side of the task 28 runs, inside the WSL Ubuntu distro. Every port is on 127.0.0.1.
#   vnc.sh prepare                   (root) /tmp/.X11-unix read-write, Docker up
#   vnc.sh server start|stop|status  TigerVNC X server :5 on 127.0.0.1:5901, xfwm4, clipboard
#   vnc.sh novnc start|stop          websockify + noVNC on 127.0.0.1:6080, to 127.0.0.1:5901
#   vnc.sh guac start|stop           (root) guacd on 127.0.0.1:4822 and Guacamole on 127.0.0.1:8080
#   vnc.sh app start|stop tk|electron [args...]   CardioSys on :5; "pid <n> display :5"
#   vnc.sh secret                    the test password (VNC and Guacamole), made on first use
#   vnc.sh screen                    the session's size, "1280 800"
#
# The password is a random test password kept in ~/winrpa-vnc of the distro user (never in the
# repository). Guacamole's files are made from it in the same folder.
set -e
here=$(cd "$(dirname "$0")" && pwd)
stress=$(dirname "$here")
user_home=$(getent passwd "${CIS_VNC_USER:-$(id -un)}" | cut -d: -f6)
dir="${CIS_VNC_DIR:-$user_home/winrpa-vnc}"
disp=:5
port=5901
geometry=${CIS_VNC_GEOMETRY:-1280x800}
mkdir -p /tmp/cardiosys

secret() {
  mkdir -p "$dir"; chmod 700 "$dir"
  if [ ! -s "$dir/secret" ]; then
    # VNC authentication uses 8 characters at most.
    head -c 64 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 8 >"$dir/secret"
    chmod 600 "$dir/secret"
  fi
  cat "$dir/secret"
}

pid_alive() { [ -f "$1" ] && kill -0 "$(cat "$1")" 2>/dev/null; }

stop_pid() {
  f="$1"
  [ -f "$f" ] || return 0
  pid=$(cat "$f"); rm -f "$f"
  if kill -0 "$pid" 2>/dev/null; then
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
    sleep 1
    kill -KILL -- "-$pid" 2>/dev/null || true
    echo "stopped $(basename "$f" .pid) (pid $pid)"
  fi
}

# Start "$@" in its own session, record its pid in $1, and return once it has left this
# wsl.exe call's session (WSL ends that session's processes when the call returns).
spawn() {
  f=$1; log=$2; shift 2
  setsid nohup "$@" >"$log" 2>&1 </dev/null &
  pid=$!
  echo "$pid" >"$f"
  n=0
  while [ "$(ps -o sid= -p "$pid" 2>/dev/null | tr -d ' ')" != "$pid" ]; do
    n=$((n + 1))
    if [ $n -gt 50 ] || ! kill -0 "$pid" 2>/dev/null; then
      echo "did not start: $*" >&2; cat "$log" >&2; exit 4
    fi
    sleep 0.1
  done
}

wait_port() {
  n=0
  until ss -ltnH "sport = :$1" 2>/dev/null | grep -q .; do
    n=$((n + 1)); [ $n -gt "${2:-100}" ] && { echo "nothing listens on $1" >&2; return 1; }
    sleep 0.2
  done
}

x_env() {
  export DISPLAY=$disp
  # WSLg sets WAYLAND_DISPLAY in every WSL process; GTK would then draw on WSLg's desktop.
  unset WAYLAND_DISPLAY
  export GDK_BACKEND=x11 XDG_SESSION_TYPE=x11
}

case "$1" in
  prepare)
    # WSLg mounts /tmp/.X11-unix read-only; an X server cannot make its socket there.
    if grep -q ' /tmp/.X11-unix .*[ ,]ro[ ,]' /proc/mounts; then
      mount -o remount,rw /tmp/.X11-unix; echo "remounted /tmp/.X11-unix rw"
    fi
    systemctl is-active --quiet docker || { systemctl start docker; echo "started docker"; }
    ;;
  secret)
    secret
    ;;
  server)
    case "$2" in
      start)
        if pid_alive /tmp/cardiosys/vnc-server.pid; then echo "server running $disp port $port"; exit 0; fi
        s=$(secret)
        printf '%s\n' "$s" | vncpasswd -f >"$dir/passwd"; chmod 600 "$dir/passwd"
        spawn /tmp/cardiosys/vnc-server.pid /tmp/cardiosys/vnc-server.log \
          Xtigervnc "$disp" -rfbport "$port" -localhost=1 -interface 127.0.0.1 \
          -SecurityTypes VncAuth -PasswordFile "$dir/passwd" -AlwaysShared \
          -geometry "$geometry" -depth 24 -desktop CardioSys -nolisten tcp
        wait_port "$port"
        x_env
        # A window manager (no compositor: VNC sends only what changed) and vncconfig, which
        # carries the clipboard between the X selections and the VNC viewer.
        spawn /tmp/cardiosys/vnc-wm.pid /tmp/cardiosys/vnc-wm.log xfwm4 --compositor=off
        spawn /tmp/cardiosys/vnc-config.pid /tmp/cardiosys/vnc-config.log vncconfig -nowin
        xsetroot -solid '#3a4a5a' 2>/dev/null || true
        echo "server started $disp port $port"
        ;;
      stop)
        stop_pid /tmp/cardiosys/vnc-config.pid; stop_pid /tmp/cardiosys/vnc-wm.pid
        stop_pid /tmp/cardiosys/vnc-server.pid
        ;;
      status)
        pid_alive /tmp/cardiosys/vnc-server.pid && echo "server running $disp port $port" || echo "server stopped"
        ;;
    esac
    ;;
  novnc)
    case "$2" in
      start)
        if pid_alive /tmp/cardiosys/novnc.pid; then echo "novnc running 6080"; exit 0; fi
        spawn /tmp/cardiosys/novnc.pid /tmp/cardiosys/novnc.log \
          websockify --web /usr/share/novnc 127.0.0.1:6080 127.0.0.1:$port
        wait_port 6080
        echo "novnc started 6080"
        ;;
      stop) stop_pid /tmp/cardiosys/novnc.pid ;;
    esac
    ;;
  guac)
    case "$2" in
      start)
        s=$(secret)
        mkdir -p "$dir/guac-home"
        # Guacamole's own file authentication: one user, one VNC connection.
        cat >"$dir/guac-home/user-mapping.xml" <<EOF
<user-mapping>
  <authorize username="cardio" password="$s">
    <connection name="CardioSys">
      <protocol>vnc</protocol>
      <param name="hostname">127.0.0.1</param>
      <param name="port">$port</param>
      <param name="password">$s</param>
      <!-- Guacamole otherwise resizes the VNC desktop to the browser's page area. -->
      <param name="disable-display-resize">true</param>
    </connection>
  </authorize>
</user-mapping>
EOF
        printf 'guacd-hostname: 127.0.0.1\nguacd-port: 4822\n' >"$dir/guac-home/guacamole.properties"
        # Tomcat listens on every address by default: bind its connector to 127.0.0.1.
        cat >"$dir/600-bind-loopback.sh" <<'EOF'
sed -i 's/<Connector port="8080"/<Connector address="127.0.0.1" port="8080"/' "$CATALINA_BASE/conf/server.xml"
EOF
        chmod 644 "$dir/guac-home/"*
        docker rm -f cis-guacd cis-guac >/dev/null 2>&1 || true
        # Host networking so guacd reaches the VNC server on 127.0.0.1; guacd's own -b comes
        # after the image's "-b 0.0.0.0" and wins.
        docker run -d --name cis-guacd --network host guacamole/guacd:1.6.0 -b 127.0.0.1 >/dev/null
        # An IPv4 socket: WSL forwards 127.0.0.1 listeners to Windows, not "::ffff:127.0.0.1" ones.
        docker run -d --name cis-guac --network host -e GUACAMOLE_HOME=/guac-home \
          -e CATALINA_OPTS=-Djava.net.preferIPv4Stack=true \
          -v "$dir/guac-home:/guac-home:ro" \
          -v "$dir/600-bind-loopback.sh:/opt/guacamole/entrypoint.d/600-bind-loopback.sh:ro" \
          guacamole/guacamole:1.6.0 >/dev/null
        wait_port 8080 300
        echo "guac started 8080"
        ;;
      stop) docker rm -f cis-guacd cis-guac 2>/dev/null || true ;;
    esac
    ;;
  app)
    act=$2; app=$3; shift 3 || true
    case "$act" in
      start)
        x_env
        stop_pid "/tmp/cardiosys/vnc-$app.pid"
        case "$app" in
          electron)
            exe="$user_home/winrpa-rdp/node_modules/electron/dist/electron"
            set -- "$exe" --no-sandbox --disable-gpu "$stress/electron" "$@" ;;
          tk) set -- python3 "$stress/tk/cardiosys_tk.py" "$@" ;;
          *) echo "unknown app: $app" >&2; exit 2 ;;
        esac
        export TEMP=/tmp; spawn "/tmp/cardiosys/vnc-$app.pid" "/tmp/cardiosys/vnc-$app-stdout.log" "$@"
        sleep 1
        pid=$(cat "/tmp/cardiosys/vnc-$app.pid")
        kill -0 "$pid" 2>/dev/null || { echo "the app exited at start:" >&2; cat "/tmp/cardiosys/vnc-$app-stdout.log" >&2; exit 4; }
        echo "pid $pid display $disp"
        ;;
      stop) stop_pid "/tmp/cardiosys/vnc-$app.pid" ;;
    esac
    ;;
  screen)
    x_env
    python3 -c 'import tkinter; r = tkinter.Tk(); print(r.winfo_screenwidth(), r.winfo_screenheight())'
    ;;
  *)
    echo "usage: vnc.sh prepare | secret | screen | server start|stop|status | novnc start|stop | guac start|stop | app start|stop tk|electron" >&2
    exit 2 ;;
esac
