#!/usr/bin/env bash
# Writes whether dungeon's camera vision server answers, and which model it holds, for
# node_exporter's textfile collector (modules/darwin/camera-vlm.nix). Run every 60s.
# Its memory is already in mac_process_memory_bytes{app="llama-server"}.
set -euo pipefail
IFS=$'\n\t'

URL="${CAMERA_VLM_URL:-http://127.0.0.1:8077}"
TEXTFILE_DIR="${NODE_EXPORTER_TEXTFILE_DIR:-$HOME/.local/state/node_exporter}"
mkdir -p "$TEXTFILE_DIR"
OUT="$TEXTFILE_DIR/camera_vlm.prom"
TMP="$OUT.$$"
trap 'rm -f "$TMP"' EXIT

up=0
model=""
# /health answers 503 while the model loads, so a load counts as down.
if curl -fsS --max-time 5 "$URL/health" >/dev/null 2>&1; then
  up=1
  model="$(curl -fsS --max-time 5 "$URL/v1/models" 2>/dev/null |
    sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p' | head -n 1 | tr -cd 'A-Za-z0-9._:-' || true)"
fi

{
  echo "# HELP camera_vlm_up 1 if the camera vision server answers /health."
  echo "# TYPE camera_vlm_up gauge"
  echo "camera_vlm_up ${up}"
  if [ -n "$model" ]; then
    echo "# HELP camera_vlm_model_info The model the server holds; always 1."
    echo "# TYPE camera_vlm_model_info gauge"
    echo "camera_vlm_model_info{model=\"${model}\"} 1"
  fi
} >"$TMP"
mv -f "$TMP" "$OUT"
