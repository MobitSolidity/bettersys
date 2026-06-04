#!/usr/bin/env bash
# ===========================================================================
#  Run bettersys on Linux / macOS.
#  Usage:  ./run-bettersys.sh        (GUI)
#          ./run-bettersys.sh --cli  (text-mode scan in the terminal)
# ===========================================================================
set -e
cd "$(dirname "$0")"

PY="$(command -v python3 || command -v python || true)"
if [ -z "$PY" ]; then
  echo "Python 3 was not found. Please install Python 3.9+ first."
  exit 1
fi

# Ensure psutil is available.
if ! "$PY" -c "import psutil" >/dev/null 2>&1; then
  echo "Installing one small dependency (psutil)..."
  "$PY" -m pip install --user psutil || "$PY" -m pip install psutil
fi

if [ "$1" = "--cli" ]; then
  shift
  exec "$PY" engine.py --report "$@"
else
  exec "$PY" bettersys_gui.py
fi
