# PD FOG Detector (Final Submission)

A mobile + backend system for Parkinson's Disease Freezing of Gait (FOG) risk assessment.

## Fresh Clone Quick Start (macOS)

```bash
git clone <your-repo-url>
cd FYP\ -\ New\ Version
./setup_and_run_ios.sh
```

This one command will:

1. Install/check required tooling (Python, Flutter, CocoaPods, ngrok)
2. Create `.venv` and install backend Python dependencies
3. Install Flutter and iOS Pod dependencies
4. Start backend + ngrok tunnel
5. Build and install the app on connected iPhone

Note: backend dependencies use `torch==2.2.0`, so setup automatically uses Python 3.11 (or 3.10).

If you only want setup without running the app:

```bash
./setup_macos.sh
```

If you already ran setup and only want deployment:

```bash
./run_ios_with_ngrok.sh
```

## What Is Included

- `pd_fog_detector/`: Flutter mobile app (iOS focused)
- `pd_backend/`: FastAPI backend with trained model inference
- `run_ios_with_ngrok.sh`: one-command iPhone deployment through ngrok tunnel

## Core Features

- Gait-only FOG prediction from phone motion data
- Fusion prediction using motion + uploaded EEG file
- Optional user accounts (register/login)
- Cloud history for signed-in users (SQLite-backed backend DB)
- Guest mode with local history fallback

## Run Backend

```bash
cd pd_backend
python3 -m pip install -r requirements.txt
python3 -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Alternatively, from root:

```bash
python3 -m pip install -r requirements.txt
```

## Run iOS App (recommended workflow)

From project root:

```bash
./run_ios_with_ngrok.sh
```

This script will:

1. Start backend if not running
2. Start or reuse ngrok tunnel
3. Build and install release app to connected iPhone
4. Inject tunnel URL into app using `--dart-define=API_BASE_URL=...`

## Important Notes

- Docker files were intentionally removed for final submission cleanup.
- Backend user/session/history database is created automatically at:
  - `pd_backend/data/pd_fog.db`
- Only required model artifacts are kept in `pd_backend/models/`.
- For ngrok setup, either configure it once manually or export:
  - `NGROK_AUTHTOKEN=<your-token>` before running setup.

## Tested With

- Flutter (stable channel)
- Python 3.10/3.11 for backend runtime
- FastAPI + PyTorch backend
- iPhone device deployment via Xcode signing
