#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
cd "$PROJECT_DIR"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL to capture.}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory.}"
RUNTIME_DIR="${RUNTIME_DIR:-${RUNNER_TEMP:-/home/runner/work/_temp}/omgithub-runtime}"
[[ -f "$RUNTIME_DIR/scripts/default-capture.mjs" ]] || { echo "Capture runtime not found under $RUNTIME_DIR." >&2; exit 1; }
export RUNTIME_DIR

run() {
  /usr/bin/time -p "$@"
}

run mkdir -p "$CAPTURE_DIR"
# The runtime capture opens CAPTURE_URL verbatim in its own browser, waits for
# the page and fonts to render, saves desktop/mobile PNGs, and closes that browser.
run node "$RUNTIME_DIR/scripts/default-capture.mjs"
