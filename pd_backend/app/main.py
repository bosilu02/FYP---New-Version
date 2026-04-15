#!/usr/bin/env python3
"""
PD FOG Detection Backend - Main Application

FastAPI server providing endpoints for Freezing of Gait detection:
- /api/v1/predict/gait - Motion-only prediction
- /api/v1/predict/fusion - Multi-modal prediction (Motion + EEG)
- /api/v1/health - Health check

The system uses deep learning combined with signal processing techniques
for improved accuracy.
"""

import sys
from contextlib import asynccontextmanager
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch
from fastapi import FastAPI, HTTPException, UploadFile, File, Form, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from typing import Optional, List
from loguru import logger

# Add parent directory for model imports
sys.path.insert(0, str(Path(__file__).parent.parent / "pd_model_training"))

from app.models import GaitPredictor, FusionPredictor
from app.database import AuthDatabase
from app.utils.eeg_processor import EEGProcessor

# Configure logging
logger.remove()
logger.add(
    sys.stderr,
    format="<green>{time:YYYY-MM-DD HH:mm:ss}</green> | <level>{level: <8}</level> | <cyan>{name}</cyan>:<cyan>{function}</cyan> - <level>{message}</level>",
    level="INFO"
)

# Global model instances
gait_predictor: Optional[GaitPredictor] = None
fusion_predictor: Optional[FusionPredictor] = None
eeg_processor: Optional[EEGProcessor] = None
auth_database: Optional[AuthDatabase] = None


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Load models on startup, cleanup on shutdown."""
    global gait_predictor, fusion_predictor, eeg_processor, auth_database
    
    logger.info("Starting PD FOG Detection API...")
    logger.info("Loading enhanced model with Freeze Index and Temporal Smoothing")
    
    # Determine model paths
    backend_dir = Path(__file__).parent.parent
    model_dir = backend_dir / "models"
    gait_model_path = model_dir / "gait" / "best_gait_model.pth"
    fusion_model_path = model_dir / "fusion" / "best_fusion_model.pth"
    
    logger.info(f"Looking for models in: {model_dir}")
    
    # Load gait model
    if gait_model_path.exists():
        try:
            gait_predictor = GaitPredictor(str(gait_model_path))
            logger.info(f"Gait model loaded from {gait_model_path}")
        except Exception as e:
            logger.error(f"Failed to load gait model: {e}")
    else:
        logger.warning(f"Gait model not found at {gait_model_path}")
    
    # Load fusion model
    if fusion_model_path.exists():
        try:
            fusion_predictor = FusionPredictor(str(fusion_model_path))
            logger.info(f"Fusion model loaded from {fusion_model_path}")
        except Exception as e:
            logger.error(f"Failed to load fusion model: {e}")
    else:
        logger.warning(f"Fusion model not found at {fusion_model_path}")
    
    # Initialize EEG processor
    eeg_processor = EEGProcessor()
    logger.info("EEG processor initialized")

    # Initialize auth and cloud history database
    auth_database = AuthDatabase()
    auth_database.init_db()
    logger.info("Auth/history database initialized")
    
    logger.info("API ready to serve requests")
    
    yield
    
    # Cleanup
    logger.info("Shutting down API...")
    gait_predictor = None
    fusion_predictor = None
    auth_database = None


# Create FastAPI app
app = FastAPI(
    title="PD FOG Detection API",
    description="API for Parkinson's Disease Freezing of Gait detection using motion and EEG data",
    version="1.0.0",
    lifespan=lifespan
)

# CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class MotionData(BaseModel):
    """Motion sensor data from iPhone accelerometer."""
    timestamps: List[float] = Field(..., description="Timestamps in seconds")
    x: List[float] = Field(..., description="X-axis acceleration (m/s²)")
    y: List[float] = Field(..., description="Y-axis acceleration (m/s²)")
    z: List[float] = Field(..., description="Z-axis acceleration (m/s²)")
    sample_rate: float = Field(default=100.0, description="Sample rate in Hz")


class GaitPredictionRequest(BaseModel):
    """Request for gait-only prediction."""
    motion_data: MotionData
    

class PredictionResult(BaseModel):
    """Prediction result."""
    fog_probability: float = Field(..., description="Probability of FOG (0-1)")
    fog_risk: str = Field(..., description="Risk level: Low, Moderate, High, Critical")
    confidence: float = Field(..., description="Model confidence (0-1)")
    prediction_type: str = Field(..., description="gait_only or fusion")
    details: dict = Field(default={}, description="Additional prediction details")
    timestamp: str = Field(
        default_factory=lambda: datetime.now(timezone.utc).isoformat(),
        description="ISO timestamp for this prediction",
    )


class AuthRequest(BaseModel):
    """User registration/login payload."""
    email: str = Field(..., description="User email")
    password: str = Field(..., min_length=6, max_length=128, description="User password")


class UserResponse(BaseModel):
    """Authenticated user details."""
    id: int
    email: str


class AuthResponse(BaseModel):
    """Authentication response with token."""
    token: str
    user: UserResponse


class HistoryResponse(BaseModel):
    """Remote assessment history for authenticated users."""
    items: List[PredictionResult]


class StatusResponse(BaseModel):
    """Generic status response."""
    status: str


class HealthResponse(BaseModel):
    """Health check response."""
    status: str
    gait_model_loaded: bool
    fusion_model_loaded: bool
    version: str


def get_risk_level(probability: float) -> str:
    """Convert probability to risk level."""
    if probability < 0.25:
        return "Low"
    elif probability < 0.50:
        return "Moderate"
    elif probability < 0.75:
        return "High"
    else:
        return "Critical"


def _extract_bearer_token(request: Request) -> Optional[str]:
    auth_header = request.headers.get("Authorization")
    if not auth_header:
        return None

    parts = auth_header.split(" ", 1)
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None

    token = parts[1].strip()
    return token if token else None


def _get_authenticated_user(request: Request, required: bool = True) -> Optional[dict]:
    if auth_database is None:
        if required:
            raise HTTPException(status_code=503, detail="Auth service not available")
        return None

    token = _extract_bearer_token(request)
    if token is None:
        if required:
            raise HTTPException(status_code=401, detail="Authentication required")
        return None

    user = auth_database.get_user_by_token(token)
    if user is None and required:
        raise HTTPException(status_code=401, detail="Invalid or expired session")

    return user


def _persist_prediction_if_authenticated(request: Request, prediction: PredictionResult) -> None:
    # Guest users can still run predictions; cloud persistence is optional.
    user = _get_authenticated_user(request, required=False)
    if user is None or auth_database is None:
        return

    try:
        auth_database.save_prediction(user["id"], prediction.model_dump())
    except Exception as exc:
        # Prediction should still be returned even if cloud persistence fails.
        logger.warning(f"Failed to save prediction for user {user['id']}: {exc}")


# ==================== API Endpoints ====================

@app.get("/", tags=["Root"])
async def root():
    """API root endpoint."""
    return {
        "message": "PD FOG Detection API",
        "version": "1.0.0",
        "docs": "/docs"
    }


@app.get("/api/v1/health", response_model=HealthResponse, tags=["Health"])
async def health_check():
    """Check API health and model status."""
    return HealthResponse(
        status="healthy",
        gait_model_loaded=gait_predictor is not None,
        fusion_model_loaded=fusion_predictor is not None,
        version="1.0.0"
    )


@app.post("/api/v1/auth/register", response_model=AuthResponse, tags=["Auth"])
async def register_user(payload: AuthRequest):
    """Create account and return session token."""
    if auth_database is None:
        raise HTTPException(status_code=503, detail="Auth service not available")

    try:
        user = auth_database.create_user(payload.email, payload.password)
        token = auth_database.create_session(user["id"])
        return AuthResponse(
            token=token,
            user=UserResponse(id=user["id"], email=user["email"]),
        )
    except ValueError as exc:
        message = str(exc)
        status_code = 409 if "already exists" in message.lower() else 400
        raise HTTPException(status_code=status_code, detail=message)


@app.post("/api/v1/auth/login", response_model=AuthResponse, tags=["Auth"])
async def login_user(payload: AuthRequest):
    """Authenticate user and return session token."""
    if auth_database is None:
        raise HTTPException(status_code=503, detail="Auth service not available")

    user = auth_database.authenticate_user(payload.email, payload.password)
    if user is None:
        raise HTTPException(status_code=401, detail="Invalid email or password")

    token = auth_database.create_session(user["id"])
    return AuthResponse(
        token=token,
        user=UserResponse(id=user["id"], email=user["email"]),
    )


@app.post("/api/v1/auth/logout", response_model=StatusResponse, tags=["Auth"])
async def logout_user(request: Request):
    """Invalidate current user session."""
    if auth_database is None:
        raise HTTPException(status_code=503, detail="Auth service not available")

    token = _extract_bearer_token(request)
    if token is None:
        raise HTTPException(status_code=401, detail="Authentication required")

    auth_database.delete_session(token)
    return StatusResponse(status="logged_out")


@app.get("/api/v1/user/me", response_model=UserResponse, tags=["Auth"])
async def get_current_user(request: Request):
    """Get currently authenticated user."""
    user = _get_authenticated_user(request, required=True)
    return UserResponse(id=user["id"], email=user["email"])


@app.get("/api/v1/history", response_model=HistoryResponse, tags=["History"])
async def get_remote_history(request: Request, limit: int = Query(default=200, ge=1, le=1000)):
    """Get cloud history for the logged-in user."""
    user = _get_authenticated_user(request, required=True)
    if auth_database is None:
        raise HTTPException(status_code=503, detail="History service not available")

    items = auth_database.get_history(user["id"], limit=limit)
    return HistoryResponse(items=[PredictionResult(**item) for item in items])


@app.post("/api/v1/history", response_model=StatusResponse, tags=["History"])
async def upload_history_item(request: Request, payload: PredictionResult):
    """Upload one prediction item into cloud history (migration helper)."""
    user = _get_authenticated_user(request, required=True)
    if auth_database is None:
        raise HTTPException(status_code=503, detail="History service not available")

    auth_database.save_prediction(user["id"], payload.model_dump())
    return StatusResponse(status="saved")


@app.delete("/api/v1/history", response_model=StatusResponse, tags=["History"])
async def clear_remote_history(request: Request):
    """Clear cloud history for the logged-in user."""
    user = _get_authenticated_user(request, required=True)
    if auth_database is None:
        raise HTTPException(status_code=503, detail="History service not available")

    auth_database.clear_history(user["id"])
    return StatusResponse(status="cleared")


@app.post("/api/v1/predict/gait", response_model=PredictionResult, tags=["Prediction"])
async def predict_gait(request: Request, payload: GaitPredictionRequest):
    """
    Predict FOG risk using gait (motion) data only.
    
    This endpoint accepts accelerometer data from iPhone and returns
    the probability of Freezing of Gait.
    """
    if gait_predictor is None:
        raise HTTPException(status_code=503, detail="Gait model not available")
    
    try:
        # Extract motion data
        motion = payload.motion_data
        
        # Validate data length (need at least 200 samples for one window)
        if len(motion.x) < 200:
            raise HTTPException(
                status_code=400, 
                detail=f"Insufficient data: need at least 200 samples (2s at 100Hz), got {len(motion.x)}"
            )
        
        # Convert to numpy array (samples, 3)
        motion_array = np.column_stack([motion.x, motion.y, motion.z])
        
        # Resample if needed
        if motion.sample_rate != 100.0:
            from scipy.signal import resample
            target_samples = int(len(motion_array) * 100.0 / motion.sample_rate)
            motion_array = resample(motion_array, target_samples)
        
        # Run prediction
        result = gait_predictor.predict(motion_array)
        
        prediction_response = PredictionResult(
            fog_probability=result["probability"],
            fog_risk=get_risk_level(result["probability"]),
            confidence=result["confidence"],
            prediction_type="gait_only",
            details={
                "num_windows": result.get("num_windows", 1),
                "window_probabilities": result.get("window_probs", [])
            }
        )

        _persist_prediction_if_authenticated(request, prediction_response)
        return prediction_response
        
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Gait prediction error: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/api/v1/predict/fusion", response_model=PredictionResult, tags=["Prediction"])
async def predict_fusion(
    request: Request,
    motion_timestamps: str = Form(...),
    motion_x: str = Form(...),
    motion_y: str = Form(...),
    motion_z: str = Form(...),
    motion_sample_rate: float = Form(default=100.0),
    eeg_file: UploadFile = File(...)
):
    """
    Predict FOG risk using fusion of motion and EEG data.
    
    This endpoint accepts:
    - Motion data from iPhone accelerometer (form fields)
    - EEG file upload (EDF, CSV, or TXT format)
    
    Returns the probability of Freezing of Gait with enhanced accuracy.
    """
    if fusion_predictor is None:
        raise HTTPException(status_code=503, detail="Fusion model not available")
    
    try:
        # Parse motion data from form fields
        x = [float(v) for v in motion_x.split(",")]
        y = [float(v) for v in motion_y.split(",")]
        z = [float(v) for v in motion_z.split(",")]
        
        if len(x) < 250:
            raise HTTPException(
                status_code=400,
                detail=f"Insufficient motion data: need at least 250 samples, got {len(x)}"
            )
        
        # Convert to numpy array
        motion_array = np.column_stack([x, y, z])
        
        # Resample motion if needed
        if motion_sample_rate != 100.0:
            from scipy.signal import resample
            target_samples = int(len(motion_array) * 100.0 / motion_sample_rate)
            motion_array = resample(motion_array, target_samples)
        
        # Read EEG file
        eeg_content = await eeg_file.read()
        eeg_filename = eeg_file.filename or "unknown.edf"
        
        # Process EEG file
        eeg_array = eeg_processor.process_file(eeg_content, eeg_filename)
        
        if eeg_array is None:
            raise HTTPException(
                status_code=400,
                detail="Failed to parse EEG file. Supported formats: EDF, CSV, TXT"
            )
        
        # Run fusion prediction
        result = fusion_predictor.predict(motion_array, eeg_array)
        
        prediction_response = PredictionResult(
            fog_probability=result["probability"],
            fog_risk=get_risk_level(result["probability"]),
            confidence=result["confidence"],
            prediction_type="fusion",
            details={
                "num_windows": result.get("num_windows", 1),
                "eeg_channels_used": result.get("eeg_channels", 25),
                "motion_weight": result.get("motion_weight", 0.5),
                "eeg_weight": result.get("eeg_weight", 0.5),
            }
        )

        _persist_prediction_if_authenticated(request, prediction_response)
        return prediction_response
        
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Fusion prediction error: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/api/v1/model/info", tags=["Model"])
async def model_info():
    """Get information about loaded models and enhancements."""
    info = {
        "gait_model": None,
        "fusion_model": None,
        "enhancements": {
            "freeze_index": {
                "enabled": True,
                "description": "Physics-based FOG detection using 3-8Hz power ratio",
                "weight": 0.3
            },
            "temporal_smoothing": {
                "enabled": True,
                "method": "median_filter",
                "window_size": 3
            }
        }
    }
    
    if gait_predictor is not None:
        info["gait_model"] = {
            "type": "TCN + Freeze Index",
            "input_channels": 3,
            "input_length": 200,
            "sample_rate": 100,
            "metrics": {
                "val_f1": 0.884,
                "val_auc": 0.981
            }
        }
    
    if fusion_predictor is not None:
        info["fusion_model"] = {
            "type": "Dual-TCN with Cross-Modal Attention + Freeze Index",
            "eeg_channels": 25,
            "motion_channels": 3,
            "input_length": 250,
            "sample_rate": 100,
            "metrics": {
                "val_f1": 0.802,
                "val_auc": 0.860
            }
        }
    
    return info


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)
