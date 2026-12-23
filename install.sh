#!/usr/bin/env bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "$0")"

case "${1:-install}" in
  install) action=install ;;
  --check) action=check ;;
  --uninstall|remove) action=remove ;;
  -h|--help) echo 'Usage: ./install.sh [--check | --uninstall]'; exit 0 ;;
  *) echo 'Usage: ./install.sh [--check | --uninstall]' >&2; exit 2 ;;
esac
if (( $# > 1 || EUID == 0 )); then
  echo 'Run ./install.sh as your desktop user with at most one option.' >&2
  exit 2
fi
if ! /usr/bin/python3 -c 'import tomllib' 2>/dev/null; then
  echo 'Install system Python 3.11 or newer. See README.md.' >&2
  exit 1
fi
if [[ $action == remove ]]; then
  exec /usr/bin/python3 -B setup.py remove
fi

missing=()
for cmd in hyprctl systemctl qs; do
  [[ -x /usr/bin/$cmd ]] || missing+=("$cmd")
done
/usr/bin/python3 -B -c 'from websocket import create_connection' 2>/dev/null || missing+=(python-websocket-client)
if (( ${#missing[@]} )); then
  echo "Missing dependencies: ${missing[*]}. See README.md." >&2
  exit 1
fi
if [[ -z ${HYPRLAND_INSTANCE_SIGNATURE:-} || -z ${WAYLAND_DISPLAY:-} ]] ||
   ! systemctl --user is-active --quiet graphical-session.target; then
  echo 'Run this inside Hyprland with an active systemd graphical user session.' >&2
  exit 1
fi
if [[ $action == check ]]; then
  exec /usr/bin/python3 -B setup.py check
fi
exec /usr/bin/python3 -B setup.py
