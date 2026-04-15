# Setup and Run Commands (Clone to Working App)

This file is for a new macOS laptop to clone, set up, and run the project.

## 1) Clone the repository

```bash
git clone <YOUR_REPO_URL>
cd "FYP - New Version"
```

## 2) One-command setup + iPhone install (recommended)

```bash
./setup_and_run_ios.sh
```

What this command does:
1. Runs `setup_macos.sh`
2. Installs/checks required tools (Homebrew packages/casks)
3. Creates `.venv` and installs backend Python dependencies
4. Runs Flutter dependency install + CocoaPods install
5. Starts backend + ngrok tunnel
6. Builds and installs release app on connected iPhone

## 3) Optional: configure ngrok token first

If ngrok is not configured yet on the new laptop:

```bash
export NGROK_AUTHTOKEN="<YOUR_NGROK_TOKEN>"
./setup_and_run_ios.sh
```

## 4) Run setup only (without deploy)

```bash
./setup_macos.sh
```

## 5) Run deploy only (after setup already done)

```bash
./run_ios_with_ngrok.sh
```

## 6) Manual backend run (if needed)

```bash
source .venv/bin/activate
cd pd_backend
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

## 7) Quick backend checks

```bash
curl -i http://127.0.0.1:8000/api/v1/health
curl -i -X POST http://127.0.0.1:8000/api/v1/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email":"demo@example.com","password":"secret123"}'
```