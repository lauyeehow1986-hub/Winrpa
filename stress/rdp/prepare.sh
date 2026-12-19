#!/bin/sh
# Run as root inside the WSL distro before an xrdp session starts (rdp_adapter does this):
#   wsl.exe -d Ubuntu -u root -e sh /mnt/c/.../stress/rdp/prepare.sh
#
# WSLg mounts /tmp/.X11-unix read-only, so xrdp's Xorg cannot make its socket there and every
# login fails. Remount it read-write; this lasts until WSL restarts. Then make sure xrdp is up.
set -e
if grep -q ' /tmp/.X11-unix .*[ ,]ro[ ,]' /proc/mounts; then
  mount -o remount,rw /tmp/.X11-unix
  echo "remounted /tmp/.X11-unix rw"
fi
if ! systemctl is-active --quiet xrdp; then
  systemctl start xrdp
  echo "started xrdp"
fi
port=$(grep -E '^port=' /etc/xrdp/xrdp.ini | head -n 1)
echo "xrdp $port"
