#!/usr/bin/env bash
# Set up the Moonshine speech-to-text venv that Chat Terminal's voice button uses.
#
# Creates a self-contained Python venv at ~/.chat-terminal/moonshine-venv and
# installs moonshine-voice into it. The app looks for the venv at that path
# (override with the MOONSHINE_PYTHON env var pointing at a python interpreter).
#
# Requirements (see README):
#   - macOS 15+ on Apple Silicon (the moonshine-voice wheel targets macosx_15_0_arm64)
#   - Python 3.10+ (moonshine-voice uses `str | Path` at import time, so 3.9 fails).
#     Homebrew Python is the easy route: brew install python@3.13
set -euo pipefail

VENV_DIR="${MOONSHINE_VENV_DIR:-$HOME/.chat-terminal/moonshine-venv}"

# Pick a Python 3.10+ interpreter. Prefer Homebrew builds, fall back to python3.
pick_python() {
  for cand in \
    "${MOONSHINE_SETUP_PYTHON:-}" \
    /opt/homebrew/bin/python3.13 \
    /opt/homebrew/bin/python3.12 \
    /opt/homebrew/bin/python3.11 \
    /opt/homebrew/bin/python3.10 \
    /opt/homebrew/bin/python3 \
    "$(command -v python3 || true)"; do
    [ -n "$cand" ] || continue
    [ -x "$cand" ] || command -v "$cand" >/dev/null 2>&1 || continue
    # Require 3.10+
    if "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3,10) else 1)' 2>/dev/null; then
      echo "$cand"
      return 0
    fi
  done
  return 1
}

PY="$(pick_python || true)"
if [ -z "$PY" ]; then
  echo "No Python 3.10+ found. Install one with: brew install python@3.13" >&2
  exit 1
fi
echo "==> Using interpreter: $PY ($("$PY" --version 2>&1))"

echo "==> Creating venv at $VENV_DIR"
mkdir -p "$(dirname "$VENV_DIR")"
"$PY" -m venv "$VENV_DIR"

echo "==> Installing moonshine-voice"
# Respects PIP_INDEX_URL if set, so you can point at an internal mirror:
#   PIP_INDEX_URL=https://<mirror>/simple ./scripts/setup_moonshine.sh
"$VENV_DIR/bin/python" -m pip install --upgrade pip >/dev/null
if ! "$VENV_DIR/bin/python" -m pip install moonshine-voice; then
  echo ""
  echo "pip install failed. If you saw connection errors or a 'Web Page Blocked'"
  echo "page, a corp filter (e.g. GlobalProtect) is blocking pypi.org. Options:"
  echo "  - Disconnect the VPN, re-run this script, then reconnect."
  echo "  - Point at an internal mirror: PIP_INDEX_URL=<mirror> $0"
  echo "  - pip download moonshine-voice on an unblocked machine, then install"
  echo "    the wheels offline into $VENV_DIR."
  exit 1
fi

echo ""
echo "Done. Voice input is ready."
echo "Model weights download on first transcription, then cache locally."
