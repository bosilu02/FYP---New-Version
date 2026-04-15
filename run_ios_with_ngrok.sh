#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$ROOT_DIR/pd_backend"
APP_DIR="$ROOT_DIR/pd_fog_detector"
VENV_PY="$ROOT_DIR/.venv/bin/python"

NGROK_STATIC_DOMAIN="${NGROK_STATIC_DOMAIN:-}"
DEVICE_ID="${1:-}"

BACKEND_LOG="$ROOT_DIR/.backend.log"
NGROK_LOG="$ROOT_DIR/.ngrok.log"

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

require_cmd() {
  local cmd="$1"
  local hint="$2"
  if ! command_exists "$cmd"; then
    echo "Missing required command: $cmd"
    echo "$hint"
    exit 1
  fi
}

preflight_checks() {
  require_cmd "python3" "Install Python 3 and rerun."
  require_cmd "curl" "Install curl and rerun."
  require_cmd "lsof" "Install lsof and rerun."
  require_cmd "flutter" "Install Flutter and rerun (or run ./setup_macos.sh)."
  require_cmd "ngrok" "Install ngrok and rerun (or run ./setup_macos.sh)."
}

pick_python() {
  if [[ -x "$VENV_PY" ]] && "$VENV_PY" -c "import uvicorn" >/dev/null 2>&1; then
    echo "$VENV_PY"
    return
  fi

  if python3 -c "import uvicorn" >/dev/null 2>&1; then
    echo "python3"
  else
    echo ""
  fi
}

backend_running() {
  lsof -i :8000 -sTCP:LISTEN -n -P >/dev/null 2>&1
}

start_backend() {
  local py
  py="$(pick_python)"

  if [[ -z "$py" ]]; then
    echo "No Python interpreter with uvicorn is available."
    echo "Run ./setup_macos.sh first to install backend dependencies."
    exit 1
  fi

  if backend_running; then
    echo "Backend already running on port 8000"
    return
  fi

  echo "Starting backend with $py ..."
  (
    cd "$BACKEND_DIR"
    "$py" -m uvicorn app.main:app --host 0.0.0.0 --port 8000
  ) >"$BACKEND_LOG" 2>&1 &

  for _ in {1..40}; do
    if backend_running; then
      echo "Backend started"
      return
    fi
    sleep 0.5
  done

  echo "Failed to start backend. Check $BACKEND_LOG"
  exit 1
}

get_ngrok_url() {
  curl -fsS "http://127.0.0.1:4040/api/tunnels" 2>/dev/null | \
    python3 -c "import json,sys; d=json.load(sys.stdin); urls=[t.get('public_url','') for t in d.get('tunnels',[]) if t.get('public_url','').startswith('https://')]; print(urls[0] if urls else '')" \
    2>/dev/null || true
}

start_ngrok() {
  local existing
  existing="$(get_ngrok_url)"
  if [[ -n "$existing" ]]; then
    echo "Using existing ngrok tunnel: $existing" >&2
    echo "$existing"
    return
  fi

  echo "Starting ngrok tunnel ..." >&2
  if [[ -n "$NGROK_STATIC_DOMAIN" ]]; then
    echo "Using static ngrok domain: $NGROK_STATIC_DOMAIN" >&2
    ngrok http --domain="$NGROK_STATIC_DOMAIN" 8000 >"$NGROK_LOG" 2>&1 &
  else
    ngrok http 8000 >"$NGROK_LOG" 2>&1 &
  fi

  for _ in {1..40}; do
    local url
    url="$(get_ngrok_url)"
    if [[ -n "$url" ]]; then
      echo "$url"
      return
    fi
    sleep 0.5
  done

  echo "Failed to start ngrok tunnel. Check $NGROK_LOG" >&2
  exit 1
}

pick_ios_device() {
  if [[ -n "$DEVICE_ID" ]]; then
    echo "$DEVICE_ID"
    return
  fi

  local id
  id="$(flutter devices --machine 2>/dev/null | python3 -c "import json,sys; data=json.load(sys.stdin) if sys.stdin.readable() else []; ios=[d for d in (data if isinstance(data,list) else []) if d.get('targetPlatform')=='ios']; print(ios[0].get('id','') if ios else '')" 2>/dev/null)"

  if [[ -z "$id" ]]; then
    id="$(flutter devices 2>/dev/null | awk -F'•' '/ios/{gsub(/ /, "", $2); print $2; exit}')"
  fi

  if [[ -z "$id" ]]; then
    echo ""
  else
    echo "$id"
  fi
}

main() {
  preflight_checks
  start_backend

  local ngrok_url
  ngrok_url="$(start_ngrok)"

  if [[ -z "$ngrok_url" ]]; then
    echo "Could not determine ngrok URL"
    exit 1
  fi

  echo "Tunnel URL: $ngrok_url"

  # Verify tunnel reaches backend
  if ! curl -fsS "$ngrok_url/api/v1/health" >/dev/null; then
    echo "Tunnel health check failed: $ngrok_url/api/v1/health"
    echo "Check $NGROK_LOG and $BACKEND_LOG"
    exit 1
  fi
  echo "Tunnel health check OK"

  local ios_id
  ios_id="$(pick_ios_device)"
  if [[ -z "$ios_id" ]]; then
    echo "No iOS device detected. Connect iPhone via USB and unlock it."
    exit 1
  fi

  echo "Deploying app to iPhone device: $ios_id"
  (
    cd "$APP_DIR"
    flutter run -d "$ios_id" --release --no-resident --dart-define="API_BASE_URL=$ngrok_url"
  )

  echo "Done. App built with API_BASE_URL=$ngrok_url"
}

main "$@"
