"""SQLite-backed authentication and cloud history storage."""

import hashlib
import json
import secrets
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Dict, Iterator, List, Optional


class AuthDatabase:
    """Handles user auth and remote prediction history persistence."""

    def __init__(self, db_path: Optional[str] = None):
        backend_dir = Path(__file__).parent.parent
        self._db_path = Path(db_path) if db_path else backend_dir / "data" / "pd_fog.db"
        self._db_path.parent.mkdir(parents=True, exist_ok=True)

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(str(self._db_path))
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON;")
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    def init_db(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS users (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    email TEXT NOT NULL UNIQUE,
                    password_hash TEXT NOT NULL,
                    salt TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS sessions (
                    token TEXT PRIMARY KEY,
                    user_id INTEGER NOT NULL,
                    created_at INTEGER NOT NULL,
                    expires_at INTEGER NOT NULL,
                    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                );

                CREATE TABLE IF NOT EXISTS predictions (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id INTEGER NOT NULL,
                    fog_probability REAL NOT NULL,
                    fog_risk TEXT NOT NULL,
                    confidence REAL NOT NULL,
                    prediction_type TEXT NOT NULL,
                    details_json TEXT NOT NULL,
                    timestamp TEXT NOT NULL,
                    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
                );

                CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);
                CREATE INDEX IF NOT EXISTS idx_sessions_expiry ON sessions(expires_at);
                CREATE INDEX IF NOT EXISTS idx_predictions_user_time
                    ON predictions(user_id, timestamp DESC);
                """
            )

    def create_user(self, email: str, password: str) -> Dict[str, Any]:
        normalized_email = self._normalize_email(email)
        self._validate_credentials(normalized_email, password)

        salt = secrets.token_hex(16)
        password_hash = self._hash_password(password, salt)

        with self._connect() as conn:
            existing = conn.execute(
                "SELECT id FROM users WHERE email = ?",
                (normalized_email,),
            ).fetchone()
            if existing is not None:
                raise ValueError("An account already exists for this email.")

            cursor = conn.execute(
                """
                INSERT INTO users (email, password_hash, salt, created_at)
                VALUES (?, ?, ?, ?)
                """,
                (normalized_email, password_hash, salt, self._utc_now_iso()),
            )
            return {
                "id": cursor.lastrowid,
                "email": normalized_email,
            }

    def authenticate_user(self, email: str, password: str) -> Optional[Dict[str, Any]]:
        normalized_email = self._normalize_email(email)

        with self._connect() as conn:
            row = conn.execute(
                "SELECT id, email, password_hash, salt FROM users WHERE email = ?",
                (normalized_email,),
            ).fetchone()

        if row is None:
            return None

        candidate_hash = self._hash_password(password, row["salt"])
        if not secrets.compare_digest(candidate_hash, row["password_hash"]):
            return None

        return {
            "id": row["id"],
            "email": row["email"],
        }

    def create_session(self, user_id: int, ttl_days: int = 30) -> str:
        now = int(datetime.now(timezone.utc).timestamp())
        expires_at = int((datetime.now(timezone.utc) + timedelta(days=ttl_days)).timestamp())
        # URL-safe token works directly as a Bearer token from mobile clients.
        token = secrets.token_urlsafe(48)

        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO sessions (token, user_id, created_at, expires_at)
                VALUES (?, ?, ?, ?)
                """,
                (token, user_id, now, expires_at),
            )

        return token

    def get_user_by_token(self, token: str) -> Optional[Dict[str, Any]]:
        now = int(datetime.now(timezone.utc).timestamp())

        with self._connect() as conn:
            row = conn.execute(
                """
                SELECT users.id, users.email
                FROM sessions
                JOIN users ON users.id = sessions.user_id
                WHERE sessions.token = ? AND sessions.expires_at > ?
                """,
                (token, now),
            ).fetchone()

            # Opportunistic cleanup keeps session table small without a cron job.
            conn.execute("DELETE FROM sessions WHERE expires_at <= ?", (now,))

        if row is None:
            return None

        return {
            "id": row["id"],
            "email": row["email"],
        }

    def delete_session(self, token: str) -> None:
        with self._connect() as conn:
            conn.execute("DELETE FROM sessions WHERE token = ?", (token,))

    def save_prediction(self, user_id: int, prediction: Dict[str, Any]) -> None:
        details = prediction.get("details") or {}
        timestamp = prediction.get("timestamp") or self._utc_now_iso()

        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO predictions (
                    user_id,
                    fog_probability,
                    fog_risk,
                    confidence,
                    prediction_type,
                    details_json,
                    timestamp
                )
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    user_id,
                    float(prediction.get("fog_probability", 0.0)),
                    str(prediction.get("fog_risk", "Low")),
                    float(prediction.get("confidence", 0.0)),
                    str(prediction.get("prediction_type", "gait_only")),
                    json.dumps(details),
                    str(timestamp),
                ),
            )

    def get_history(self, user_id: int, limit: int = 200) -> List[Dict[str, Any]]:
        safe_limit = max(1, min(limit, 1000))

        with self._connect() as conn:
            rows = conn.execute(
                """
                SELECT fog_probability, fog_risk, confidence, prediction_type, details_json, timestamp
                FROM predictions
                WHERE user_id = ?
                ORDER BY timestamp DESC
                LIMIT ?
                """,
                (user_id, safe_limit),
            ).fetchall()

        results: List[Dict[str, Any]] = []
        for row in rows:
            try:
                details = json.loads(row["details_json"])
                if not isinstance(details, dict):
                    details = {}
            except json.JSONDecodeError:
                details = {}

            results.append(
                {
                    "fog_probability": float(row["fog_probability"]),
                    "fog_risk": row["fog_risk"],
                    "confidence": float(row["confidence"]),
                    "prediction_type": row["prediction_type"],
                    "details": details,
                    "timestamp": row["timestamp"],
                }
            )

        return results

    def clear_history(self, user_id: int) -> None:
        with self._connect() as conn:
            conn.execute("DELETE FROM predictions WHERE user_id = ?", (user_id,))

    def _validate_credentials(self, email: str, password: str) -> None:
        if "@" not in email or "." not in email:
            raise ValueError("Please provide a valid email address.")
        if len(password) < 6:
            raise ValueError("Password must be at least 6 characters long.")

    def _normalize_email(self, email: str) -> str:
        return email.strip().lower()

    def _hash_password(self, password: str, salt: str) -> str:
        digest = hashlib.pbkdf2_hmac(
            "sha256",
            password.encode("utf-8"),
            bytes.fromhex(salt),
            200_000,
        )
        return digest.hex()

    def _utc_now_iso(self) -> str:
        return datetime.now(timezone.utc).isoformat()
