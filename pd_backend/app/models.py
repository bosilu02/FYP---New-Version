#!/usr/bin/env python3
"""
Model Predictor Classes

Wraps the trained PyTorch models for inference.
Handles normalization, windowing, and prediction aggregation.

IMPORTANT: These model architectures must EXACTLY match the training code:
- Gait model: Uses causal convolutions with Chomp1d
- Fusion model: Uses same-padding convolutions

ENHANCEMENTS:
- Freeze Index: Clinical FOG detection based on 3-8Hz power ratio
- Temporal Smoothing: Majority voting across windows for stability
"""

import numpy as np
import torch
import torch.nn as nn
from pathlib import Path
from typing import Dict, List, Optional, Tuple
from loguru import logger
from scipy import signal as scipy_signal

# SIGNAL PROCESSING UTILITIES (Freeze Index)

def compute_freeze_index(accel_data: np.ndarray, fs: float = 100.0) -> float:
    """
    Compute Freeze Index from accelerometer data.
    
    FOG is characterized by high-frequency trembling (3-8 Hz) during attempted walking.
    The Freeze Index is the ratio of power in the freeze band (3-8 Hz) to 
    the locomotion band (0.5-3 Hz).
    
    FI = Power(3-8 Hz) / Power(0.5-3 Hz)
    
    Higher FI indicates higher likelihood of FOG.
    
    Args:
        accel_data: Accelerometer data of shape (samples, 3) or (samples,)
        fs: Sampling frequency in Hz
        
    Returns:
        Freeze Index value (0 to ~10+, with >2.0 suggesting FOG)
    """
    if accel_data.ndim == 2:
        # Use vertical axis (first column) or magnitude
        magnitude = np.sqrt(np.sum(accel_data**2, axis=1))
    else:
        magnitude = accel_data
    
    # Compute power spectral density
    freqs, psd = scipy_signal.welch(magnitude, fs=fs, nperseg=min(256, len(magnitude)))
    
    # Define frequency bands
    locomotion_band = (freqs >= 0.5) & (freqs <= 3.0)
    freeze_band = (freqs >= 3.0) & (freqs <= 8.0)
    
    # Calculate power in each band (use trapezoid for NumPy 2.0+ compatibility)
    trapz_func = np.trapezoid if hasattr(np, 'trapezoid') else np.trapz
    locomotion_power = trapz_func(psd[locomotion_band], freqs[locomotion_band])
    freeze_power = trapz_func(psd[freeze_band], freqs[freeze_band])
    
    # Avoid division by zero
    if locomotion_power < 1e-10:
        return 0.0
    
    freeze_index = freeze_power / locomotion_power
    return float(freeze_index)


def freeze_index_to_probability(fi: float, threshold: float = 2.0, scale: float = 1.5) -> float:
    """
    Convert Freeze Index to a probability-like score.
    
    Uses a sigmoid-like transformation centered at the threshold.
    
    Args:
        fi: Freeze Index value
        threshold: FI value where probability is 0.5
        scale: Controls steepness of the transition
        
    Returns:
        Probability-like score between 0 and 1
    """
    # Sigmoid transformation
    prob = 1 / (1 + np.exp(-scale * (fi - threshold)))
    return float(prob)

# GAIT MODEL ARCHITECTURE (matches train_gait.py checkpoint structure)

class GaitTemporalBlock(nn.Module):
    """
    Temporal block for Gait model - matches checkpoint structure.
    Uses conv1/bn1/conv2/bn2 naming (not sequential net).
    """
    
    def __init__(
        self,
        in_channels: int,
        out_channels: int,
        kernel_size: int,
        dilation: int,
        dropout: float
    ):
        super().__init__()
        
        padding = (kernel_size - 1) * dilation
        
        self.conv1 = nn.Conv1d(
            in_channels, out_channels, kernel_size,
            padding=padding, dilation=dilation
        )
        self.bn1 = nn.BatchNorm1d(out_channels)
        
        self.conv2 = nn.Conv1d(
            out_channels, out_channels, kernel_size,
            padding=padding, dilation=dilation
        )
        self.bn2 = nn.BatchNorm1d(out_channels)
        
        self.dropout = nn.Dropout(dropout)
        self.chomp_size = padding
        
        # Residual connection
        self.downsample = nn.Conv1d(in_channels, out_channels, 1) \
            if in_channels != out_channels else nn.Identity()
    
    def _chomp(self, x: torch.Tensor) -> torch.Tensor:
        """Remove extra padding for causal convolutions."""
        if self.chomp_size > 0:
            return x[:, :, :-self.chomp_size].contiguous()
        return x
    
    def forward(self, x: torch.Tensor) -> torch.Tensor:
        # First conv block
        out = self.conv1(x)
        out = self._chomp(out)
        out = self.bn1(out)
        out = torch.relu(out)
        out = self.dropout(out)
        
        # Second conv block
        out = self.conv2(out)
        out = self._chomp(out)
        out = self.bn2(out)
        out = torch.relu(out)
        out = self.dropout(out)
        
        # Residual
        res = self.downsample(x)
        return torch.relu(out + res)


class GaitModel(nn.Module):
    """
    Gait-only FOG detection model - matches checkpoint structure.
    
    Classifier: 512 -> 128 -> 1 (two layers only!)
    """
    
    def __init__(
        self,
        input_channels: int = 3,
        tcn_channels: list = [64, 128, 256, 256],
        kernel_size: int = 7,
        dropout: float = 0.3,
    ):
        super().__init__()
        
        layers = []
        num_levels = len(tcn_channels)
        
        for i in range(num_levels):
            dilation = 2 ** i
            in_ch = input_channels if i == 0 else tcn_channels[i - 1]
            out_ch = tcn_channels[i]
            
            layers.append(GaitTemporalBlock(
                in_ch, out_ch, kernel_size,
                dilation=dilation, dropout=dropout
            ))
        
        self.tcn = nn.Sequential(*layers)
        
        # Dual pooling
        self.gap = nn.AdaptiveAvgPool1d(1)
        self.gmp = nn.AdaptiveMaxPool1d(1)
        
        # Classifier - MUST match checkpoint: 512 -> 128 -> 1
        feature_dim = tcn_channels[-1] * 2  # 256 * 2 = 512
        self.classifier = nn.Sequential(
            nn.Linear(feature_dim, 128),     # 0: 512 -> 128
            nn.ReLU(inplace=True),           # 1
            nn.Dropout(dropout),             # 2
            nn.Linear(128, 1),               # 3: 128 -> 1
        )
        
    def forward(self, x: torch.Tensor) -> torch.Tensor:
        features = self.tcn(x)
        
        avg_pool = self.gap(features).squeeze(-1)
        max_pool = self.gmp(features).squeeze(-1)
        pooled = torch.cat([avg_pool, max_pool], dim=1)
        
        logits = self.classifier(pooled)
        return logits

# FUSION MODEL ARCHITECTURE (matches fusion_model.py)

class FusionTemporalBlock(nn.Module):
    """
    Temporal block with dilated convolutions for Fusion model.
    Uses same-padding (non-causal) as in fusion_model.py.
    """
    
    def __init__(
        self,
        in_channels: int,
        out_channels: int,
        kernel_size: int,
        dilation: int,
        dropout: float = 0.2,
    ):
        super().__init__()
        
        padding = (kernel_size - 1) * dilation // 2  # Same padding
        
        self.conv1 = nn.Conv1d(
            in_channels, out_channels, kernel_size,
            padding=padding, dilation=dilation
        )
        self.bn1 = nn.BatchNorm1d(out_channels)
        
        self.conv2 = nn.Conv1d(
            out_channels, out_channels, kernel_size,
            padding=padding, dilation=dilation
        )
        self.bn2 = nn.BatchNorm1d(out_channels)
        
        self.dropout = nn.Dropout(dropout)
        self.downsample = nn.Conv1d(in_channels, out_channels, 1) if in_channels != out_channels else None
        
    def forward(self, x: torch.Tensor) -> torch.Tensor:
        residual = x
        
        out = self.conv1(x)
        out = self.bn1(out)
        out = torch.nn.functional.gelu(out)
        out = self.dropout(out)
        
        out = self.conv2(out)
        out = self.bn2(out)
        out = torch.nn.functional.gelu(out)
        out = self.dropout(out)
        
        if self.downsample is not None:
            residual = self.downsample(residual)
            
        return torch.nn.functional.gelu(out + residual)


class FusionTCNEncoder(nn.Module):
    """TCN encoder for Fusion model."""
    
    def __init__(
        self,
        input_channels: int,
        hidden_channels: list = [64, 128, 256, 256],
        kernel_size: int = 7,
        dropout: float = 0.2,
    ):
        super().__init__()
        
        layers = []
        all_channels = [input_channels] + hidden_channels
        
        for i in range(len(hidden_channels)):
            in_ch = all_channels[i]
            out_ch = all_channels[i + 1]
            dilation = 2 ** i
            layers.append(FusionTemporalBlock(in_ch, out_ch, kernel_size, dilation, dropout))
        
        self.tcn = nn.Sequential(*layers)
        self.output_channels = hidden_channels[-1]
        
    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.tcn(x)


class CrossModalAttention(nn.Module):
    """Cross-modal attention between EEG and Motion features."""
    
    def __init__(self, dim: int, num_heads: int = 4, dropout: float = 0.1):
        super().__init__()
        
        self.num_heads = num_heads
        self.head_dim = dim // num_heads
        self.scale = self.head_dim ** -0.5
        
        self.q_proj = nn.Linear(dim, dim)
        self.k_proj = nn.Linear(dim, dim)
        self.v_proj = nn.Linear(dim, dim)
        self.out_proj = nn.Linear(dim, dim)
        
        self.dropout = nn.Dropout(dropout)
        self.norm1 = nn.LayerNorm(dim)
        self.norm2 = nn.LayerNorm(dim)
        
    def forward(self, query: torch.Tensor, key_value: torch.Tensor) -> torch.Tensor:
        B, T, D = query.shape
        
        q = self.q_proj(query).view(B, T, self.num_heads, self.head_dim).transpose(1, 2)
        k = self.k_proj(key_value).view(B, T, self.num_heads, self.head_dim).transpose(1, 2)
        v = self.v_proj(key_value).view(B, T, self.num_heads, self.head_dim).transpose(1, 2)
        
        attn = torch.matmul(q, k.transpose(-2, -1)) * self.scale
        attn = torch.nn.functional.softmax(attn, dim=-1)
        attn = self.dropout(attn)
        
        out = torch.matmul(attn, v)
        out = out.transpose(1, 2).contiguous().view(B, T, D)
        out = self.out_proj(out)
        
        return self.norm1(query + out)


class FusionModel(nn.Module):
    """
    Fusion FOG detection model combining EEG and Motion.
    
    This matches the FusionFOGModel architecture from training.
    Uses avg+max pooling (512 dim) and binary classification (sigmoid).
    """
    
    def __init__(
        self,
        eeg_channels: int = 25,
        motion_channels: int = 3,
        hidden_channels: list = [64, 128, 256, 256],
        kernel_size: int = 7,
        dropout: float = 0.3,
        num_heads: int = 4,
        num_classes: int = 1,  # Binary classification with sigmoid
    ):
        super().__init__()
        
        # Separate encoders for each modality (uses same-padding TCN)
        self.eeg_encoder = FusionTCNEncoder(
            input_channels=eeg_channels,
            hidden_channels=hidden_channels,
            kernel_size=kernel_size,
            dropout=dropout,
        )
        
        self.motion_encoder = FusionTCNEncoder(
            input_channels=motion_channels,
            hidden_channels=hidden_channels,
            kernel_size=kernel_size,
            dropout=dropout,
        )
        
        self.feature_dim = hidden_channels[-1]  # 256
        
        # Cross-modal attention
        self.eeg_to_motion_attn = CrossModalAttention(self.feature_dim, num_heads, dropout)
        self.motion_to_eeg_attn = CrossModalAttention(self.feature_dim, num_heads, dropout)
        
        # Fusion normalization (avg + max = 512 dim)
        self.fusion_norm = nn.LayerNorm(self.feature_dim * 2)
        
        # Classifier
        self.classifier = nn.Sequential(
            nn.Linear(self.feature_dim * 2, 256),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(256, 128),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(128, num_classes),
        )
        
    def forward(self, eeg: torch.Tensor, motion: torch.Tensor) -> torch.Tensor:
        # Encode each modality
        eeg_feat = self.eeg_encoder(eeg)  # (B, C, T)
        motion_feat = self.motion_encoder(motion)  # (B, C, T)
        
        # Transpose for attention (B, T, C)
        eeg_feat_t = eeg_feat.transpose(1, 2)
        motion_feat_t = motion_feat.transpose(1, 2)
        
        # Cross-modal attention
        eeg_enhanced = self.eeg_to_motion_attn(eeg_feat_t, motion_feat_t)
        motion_enhanced = self.motion_to_eeg_attn(motion_feat_t, eeg_feat_t)
        
        # Global pooling (both avg and max) - matches training
        eeg_pooled = torch.cat([
            eeg_enhanced.mean(dim=1),
            eeg_enhanced.max(dim=1)[0]
        ], dim=-1)  # (B, 512)
        
        motion_pooled = torch.cat([
            motion_enhanced.mean(dim=1),
            motion_enhanced.max(dim=1)[0]
        ], dim=-1)  # (B, 512)
        
        # Combine: average the pooled features
        combined = (eeg_pooled + motion_pooled) / 2  # (B, 512)
        combined = self.fusion_norm(combined)
        
        # Classify
        logits = self.classifier(combined)
        return logits


class GaitPredictor:
    """Wrapper for gait-only prediction."""
    
    def __init__(self, model_path: str):
        self.device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
        
        # Load checkpoint
        checkpoint = torch.load(model_path, map_location=self.device, weights_only=False)
        
        # Get normalization stats (key is 'norm_stats' in checkpoint)
        norm_stats = checkpoint.get("norm_stats", {})
        self.norm_mean = np.array(norm_stats.get("mean", [0, 0, 0]))
        self.norm_std = np.array(norm_stats.get("std", [1, 1, 1]))
        
        # Build model with same architecture as training (GaitTCN)
        self.model = GaitModel(
            input_channels=3,
            tcn_channels=[64, 128, 256, 256],
            kernel_size=7,
            dropout=0.3,
        )
        
        # Load weights
        self.model.load_state_dict(checkpoint["model_state_dict"])
        self.model.to(self.device)
        self.model.eval()
        
        logger.info(f"Gait model loaded on {self.device}")
        logger.info(f"Normalization: mean={self.norm_mean}, std={self.norm_std}")
        
    def normalize(self, data: np.ndarray) -> np.ndarray:
        """Apply fixed normalization from training."""
        return (data - self.norm_mean) / (self.norm_std + 1e-8)
    
    def create_windows(self, data: np.ndarray, window_size: int = 200, stride: int = 50) -> np.ndarray:
        """Create sliding windows from continuous data. Window size matches training (200 samples = 2s at 100Hz)."""
        windows = []
        for start in range(0, len(data) - window_size + 1, stride):
            window = data[start:start + window_size]
            windows.append(window)
        return np.array(windows)
    
    def predict(self, motion_data: np.ndarray) -> Dict:
        """
        Predict FOG probability from motion data.
        
        Uses hybrid approach:
        1. TCN deep learning model for pattern recognition
        2. Freeze Index for physics-based FOG detection
        3. Temporal smoothing (majority voting) for stability
        
        Args:
            motion_data: numpy array of shape (samples, 3) - AccV, AccML, AccAP
            
        Returns:
            Dictionary with probability, confidence, and details
        """
        # Normalize
        normalized = self.normalize(motion_data)
        
        # Create windows (200 samples = 2 seconds at 100Hz, matching training)
        windows = self.create_windows(normalized, window_size=200, stride=50)
        
        if len(windows) == 0:
            raise ValueError("Not enough data to create windows")
        
        # Convert to tensor (batch, channels, time)
        x = torch.from_numpy(windows).float().transpose(1, 2).to(self.device)
        
        # === TCN Prediction ===
        with torch.no_grad():
            logits = self.model(x)
            # Binary classification - use sigmoid
            tcn_probs = torch.sigmoid(logits).squeeze(-1).cpu().numpy()
        
        # === Freeze Index Calculation ===
        # Compute FI for each window (use original unnormalized data for frequency analysis)
        raw_windows = self.create_windows(motion_data, window_size=200, stride=50)
        freeze_indices = []
        fi_probs = []
        for window in raw_windows:
            fi = compute_freeze_index(window, fs=100.0)
            freeze_indices.append(fi)
            fi_probs.append(freeze_index_to_probability(fi))
        
        freeze_indices = np.array(freeze_indices)
        fi_probs = np.array(fi_probs)
        
        # === Hybrid Fusion ===
        # Combine TCN and Freeze Index (weighted average)
        # TCN is better for learned patterns, FI is physics-based backup
        tcn_weight = 0.7
        fi_weight = 0.3
        hybrid_probs = tcn_weight * tcn_probs + fi_weight * fi_probs
        
        # === Temporal Smoothing (Majority Voting) ===
        # Apply smoothing: require agreement across windows
        # Use a sliding median filter for robustness
        if len(hybrid_probs) >= 3:
            # Median filter smoothing
            from scipy.ndimage import median_filter
            smoothed_probs = median_filter(hybrid_probs, size=3)
        else:
            smoothed_probs = hybrid_probs
        
        # Final aggregation
        mean_prob = float(np.mean(smoothed_probs))
        
        # Confidence based on agreement between TCN and FI, and low variance
        tcn_fi_agreement = 1 - abs(np.mean(tcn_probs) - np.mean(fi_probs))
        variance_confidence = 1 - np.std(smoothed_probs)
        confidence = float(0.6 * tcn_fi_agreement + 0.4 * variance_confidence)
        
        return {
            "probability": mean_prob,
            "confidence": max(0.5, min(1.0, confidence)),
            "num_windows": len(windows),
            "window_probs": smoothed_probs.tolist(),
            "tcn_probability": float(np.mean(tcn_probs)),
            "freeze_index_probability": float(np.mean(fi_probs)),
            "mean_freeze_index": float(np.mean(freeze_indices)),
            "analysis": {
                "tcn_weight": tcn_weight,
                "fi_weight": fi_weight,
                "smoothing": "median_filter"
            }
        }


# Import EEG biomarkers module
try:
    from app.eeg_biomarkers import analyze_eeg_for_fog, compute_all_biomarkers
    EEG_BIOMARKERS_AVAILABLE = True
    logger.info("EEG Biomarkers module loaded successfully")
except ImportError:
    EEG_BIOMARKERS_AVAILABLE = False
    logger.warning("EEG Biomarkers module not available, using basic analysis")


class FusionPredictor:
    """
    Wrapper for fusion (EEG + Motion) prediction.
    
    This predictor implements a multi-level fusion approach:
    1. Deep Learning: Cross-modal attention fusion model
    2. Signal Processing: Freeze Index from accelerometer
    3. Clinical Biomarkers: EEG-based PD/FOG indicators
    
    The final prediction combines all three for maximum accuracy.
    """
    
    def __init__(self, model_path: str):
        self.device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
        
        # Load checkpoint
        checkpoint = torch.load(model_path, map_location=self.device, weights_only=False)
        
        # Build model with same architecture as training
        self.model = FusionModel(
            eeg_channels=25,
            motion_channels=3,
            hidden_channels=[64, 128, 256, 256],
            kernel_size=7,
            dropout=0.3,  # Match training dropout
            num_heads=4,
            num_classes=1,  # Binary classification
        )
        
        # Load weights
        self.model.load_state_dict(checkpoint["model_state_dict"])
        self.model.to(self.device)
        self.model.eval()
        
        logger.info(f"Fusion model loaded on {self.device}")
    
    def normalize_zscore(self, data: np.ndarray) -> np.ndarray:
        """Apply per-window z-score normalization."""
        mean = np.mean(data, axis=0, keepdims=True)
        std = np.std(data, axis=0, keepdims=True) + 1e-8
        return (data - mean) / std
    
    def create_windows(self, data: np.ndarray, window_size: int = 250, stride: int = 50) -> np.ndarray:
        """Create sliding windows from continuous data."""
        windows = []
        for start in range(0, len(data) - window_size + 1, stride):
            window = data[start:start + window_size]
            # Z-score normalize each window
            window = self.normalize_zscore(window)
            windows.append(window)
        return np.array(windows)
    
    def predict(self, motion_data: np.ndarray, eeg_data: np.ndarray) -> Dict:
        """
        Predict FOG probability using multi-level fusion approach.
        
        This implements a research-grade prediction pipeline:
        
        Level 1: Deep Learning Fusion
        - Cross-modal attention between EEG and Motion
        - Captures complex spatiotemporal patterns
        
        Level 2: Signal Processing (Freeze Index)
        - Physics-based FOG detection from accelerometer
        - Clinically validated 3-8 Hz power ratio
        
        Level 3: Clinical EEG Biomarkers (NEW)
        - Theta/Alpha ratio (primary PD/FOG indicator)
        - Frontal theta power
        - Beta asymmetry
        - Spectral entropy
        - Frontal-central connectivity
        
        Final prediction: Weighted ensemble of all three levels
        
        Args:
            motion_data: numpy array of shape (samples, 3)
            eeg_data: numpy array of shape (samples, 25)
            
        Returns:
            Dictionary with probability, confidence, biomarkers, and details
        """
        # Create windows for each modality
        motion_windows = self.create_windows(motion_data, window_size=250, stride=50)
        eeg_windows = self.create_windows(eeg_data, window_size=250, stride=50)
        
        # Use minimum number of windows
        n_windows = min(len(motion_windows), len(eeg_windows))
        if n_windows == 0:
            raise ValueError("Not enough data to create windows")
        
        motion_windows = motion_windows[:n_windows]
        eeg_windows = eeg_windows[:n_windows]
        
        # Convert to tensors (batch, channels, time)
        motion_t = torch.from_numpy(motion_windows).float().transpose(1, 2).to(self.device)
        eeg_t = torch.from_numpy(eeg_windows).float().transpose(1, 2).to(self.device)


        with torch.no_grad():
            logits = self.model(eeg_t, motion_t)
            fusion_probs = torch.sigmoid(logits).squeeze(-1).cpu().numpy()
        
        dl_probability = float(np.mean(fusion_probs))


        raw_motion_windows = []
        for start in range(0, len(motion_data) - 250 + 1, 50):
            raw_motion_windows.append(motion_data[start:start + 250])
        raw_motion_windows = raw_motion_windows[:n_windows]
        
        freeze_indices = []
        fi_probs = []
        for window in raw_motion_windows:
            fi = compute_freeze_index(window, fs=100.0)
            freeze_indices.append(fi)
            fi_probs.append(freeze_index_to_probability(fi))
        
        fi_probability = float(np.mean(fi_probs))
        mean_freeze_index = float(np.mean(freeze_indices))


        eeg_analysis = {}
        eeg_probability = 0.5  # Default if biomarkers unavailable
        
        if EEG_BIOMARKERS_AVAILABLE:
            try:
                eeg_analysis = analyze_eeg_for_fog(eeg_data, fs=100.0)
                eeg_probability = eeg_analysis.get('fog_probability', 0.5)
                logger.info(f"EEG Biomarkers: TAR={eeg_analysis.get('tar_value', 0):.2f}, "
                           f"FOG prob={eeg_probability:.2f}")
            except Exception as e:
                logger.warning(f"EEG biomarker analysis failed: {e}")
                eeg_probability = 0.5

        # ADAPTIVE MULTI-LEVEL FUSION (Research-Grade)

        # Dynamic weighting based on biomarker clarity:
        # - When EEG shows CLEAR pathology (high TAR), trust it more
        # - When EEG is ambiguous, rely more on DL and motion
        #
        # Base weights:
        # - Deep Learning (25-40%): Pattern recognition
        # - EEG Biomarkers (35-55%): Clinically validated, PRIMARY indicator
        # - Freeze Index (15-25%): Physics-based motion analysis
        
        tar = eeg_analysis.get('tar_value', 1.0) if eeg_analysis else 1.0
        
        # Adaptive weighting based on TAR clarity
        if tar > 5.0:
            # Very clear EEG pathology - trust biomarkers heavily
            dl_weight = 0.20
            eeg_weight = 0.60
            fi_weight = 0.20

        elif tar > 2.0:
            # Moderate EEG pathology
            dl_weight = 0.30
            eeg_weight = 0.50
            fi_weight = 0.20

        elif tar < 0.5:
            # Very healthy EEG - trust biomarkers heavily (negative evidence)
            dl_weight = 0.25
            eeg_weight = 0.55
            fi_weight = 0.20

        else:
            # Ambiguous EEG - balanced fusion
            dl_weight = 0.40
            eeg_weight = 0.35
            fi_weight = 0.25

        
        # Compute weighted ensemble probability
        ensemble_probability = (
            dl_weight * dl_probability +
            eeg_weight * eeg_probability +
            fi_weight * fi_probability
        )


        # TEMPORAL SMOOTHING

        # Apply per-window weighting then smooth
        per_window_probs = (
            dl_weight * fusion_probs +
            eeg_weight * eeg_probability +  # EEG biomarkers are global
            fi_weight * np.array(fi_probs)
        )
        
        if len(per_window_probs) >= 3:
            from scipy.ndimage import median_filter
            smoothed_probs = median_filter(per_window_probs, size=3)
        else:
            smoothed_probs = per_window_probs
        
        final_probability = float(np.mean(smoothed_probs))

        # CONFIDENCE CALCULATION

        # Higher confidence when all three methods agree
        methods = [dl_probability, eeg_probability, fi_probability]
        method_agreement = 1 - np.std(methods)  # Higher if methods agree
        variance_confidence = 1 - np.std(smoothed_probs)  # Higher if stable over time
        
        # EEG biomarker strength (higher TAR = more confident in detection)
        tar = eeg_analysis.get('tar_value', 1.0) if eeg_analysis else 1.0
        biomarker_strength = min(1.0, tar / 2.0)  # Saturates at TAR=2
        
        confidence = float(
            0.4 * method_agreement +
            0.3 * variance_confidence +
            0.3 * biomarker_strength
        )

        # BUILD RESPONSE

        result = {
            "probability": final_probability,
            "confidence": max(0.5, min(1.0, confidence)),
            "num_windows": n_windows,
            "eeg_channels": eeg_data.shape[1] if len(eeg_data.shape) > 1 else 1,
            
            # Individual method probabilities
            "deep_learning_probability": dl_probability,
            "eeg_biomarker_probability": eeg_probability,
            "freeze_index_probability": fi_probability,
            "mean_freeze_index": mean_freeze_index,
            
            # Fusion weights
            "fusion_weights": {
                "deep_learning": dl_weight,
                "eeg_biomarkers": eeg_weight,
                "freeze_index": fi_weight,
            },
            
            # Method agreement
            "method_agreement": float(method_agreement),
        }
        
        # Add EEG biomarker details if available
        if eeg_analysis:
            result["eeg_biomarkers"] = {
                "theta_alpha_ratio": eeg_analysis.get('tar_value', 0),
                "interpretation": eeg_analysis.get('interpretation', 'N/A'),
                "contributions": eeg_analysis.get('contributions', {}),
                "biomarkers": eeg_analysis.get('biomarkers', {}),
            }
        
        return result

