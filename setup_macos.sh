#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKEND_DIR="$ROOT_DIR/pd_backend"
APP_DIR="$ROOT_DIR/pd_fog_detector"
VENV_DIR="$ROOT_DIR/.venv"
PYTHON_CMD=""

command_exists() {
  command -v "$1" >/dev/null 2>&1
}

info() {
  echo "[setup] $1"
}

warn() {
  echo "[setup] WARNING: $1"
}

fail() {
  echo "[setup] ERROR: $1"
  exit 1
}

ensure_brew() {
  if ! command_exists brew; then
    fail "Homebrew is required on macOS. Install from https://brew.sh and rerun."
  fi
}

install_brew_formula() {
  local formula="$1"
  if brew list "$formula" >/dev/null 2>&1; then
    info "$formula already installed"
  else
    info "Installing $formula via Homebrew"
    brew install "$formula"
  fi
}

install_brew_cask() {
  local cask="$1"
  if brew list --cask "$cask" >/dev/null 2>&1; then
    info "$cask already installed"
  else
    info "Installing $cask via Homebrew cask"
    brew install --cask "$cask"
  fi
}

ensure_system_tools() {
  ensure_brew

  if ! command_exists python3; then
    install_brew_formula python
  fi

  if ! command_exists flutter; then
    install_brew_cask flutter
  fi

  if ! command_exists pod; then
    install_brew_formula cocoapods
  fi

  if ! command_exists ngrok; then
    install_brew_formula ngrok/ngrok/ngrok
  fi

  if ! command_exists xcode-select || ! xcode-select -p >/dev/null 2>&1; then
    fail "Xcode Command Line Tools are missing. Install them and rerun."
  fi
}

resolve_backend_python() {
  if command_exists python3.11; then
    PYTHON_CMD="python3.11"
  elif command_exists python3.10; then
    PYTHON_CMD="python3.10"
  else
    info "Installing python@3.11 for backend compatibility"
    install_brew_formula python@3.11

    if command_exists python3.11; then
      PYTHON_CMD="python3.11"
    else
      local brew_py311
      brew_py311="$(brew --prefix python@3.11 2>/dev/null)/bin/python3.11"
      if [[ -x "$brew_py311" ]]; then
        PYTHON_CMD="$brew_py311"
      fi
    fi
  fi

  if [[ -z "$PYTHON_CMD" ]]; then
    fail "Could not find a Python 3.10/3.11 interpreter required for torch==2.2.0."
  fi

  info "Using backend Python interpreter: $PYTHON_CMD"
}

setup_python_env() {
  info "Setting up backend Python virtual environment"

  rm -rf "$VENV_DIR"
  "$PYTHON_CMD" -m venv "$VENV_DIR"

  "$VENV_DIR/bin/python" -m pip install --upgrade pip setuptools wheel
  "$VENV_DIR/bin/pip" install -r "$BACKEND_DIR/requirements.txt"
}

setup_flutter_deps() {
  info "Installing Flutter dependencies"
  (
    cd "$APP_DIR"
    flutter pub get
  )

  info "Installing iOS pods"
  (
    cd "$APP_DIR/ios"
    pod install
  )
}

configure_ngrok_auth() {
  if [[ -n "${NGROK_AUTHTOKEN:-}" ]]; then
    info "Configuring ngrok authtoken from NGROK_AUTHTOKEN"
    ngrok config add-authtoken "$NGROK_AUTHTOKEN" >/dev/null
  else
    warn "NGROK_AUTHTOKEN not set. You can still run if ngrok is already configured."
  fi
}

main() {
  ensure_system_tools
  resolve_backend_python
  setup_python_env
  setup_flutter_deps
  configure_ngrok_auth

  info "Setup complete. Next step: ./run_ios_with_ngrok.sh"
}

main "$@"
