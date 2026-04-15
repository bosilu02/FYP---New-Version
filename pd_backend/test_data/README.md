# Test Data Files for PD FOG Detection

## Overview
This directory contains synthetic test data for validating the FOG detection system. Each test scenario includes both EEG (25 channels) and motion (3-axis accelerometer) data.

## Test Files

### 1. No FOG (Healthy/Normal)
**Files:**
- `eeg_no_fog.csv` - Healthy EEG with low Theta/Alpha Ratio (TAR < 1.0)
- `motion_no_fog.csv` - Normal walking pattern, low Freeze Index (FI < 1.0)

**Characteristics:**
- Alpha dominance (8-13 Hz)
- Low frontal theta
- Smooth, regular gait
- Expected Result: **FOG Probability < 20%**

### 2. With FOG (Pathological)
**Files:**
- `eeg_with_fog.csv` - Pathological EEG with high TAR (> 3.0)
- `motion_with_fog.csv` - Freezing episode with high-frequency trembling

**Characteristics:**
- High Theta/Alpha Ratio (TAR > 3.0)
- Increased frontal theta power
- High Freeze Index (FI > 3.0) - trembling at 3-8 Hz
- Beta asymmetry
- Expected Result: **FOG Probability > 70%**

### 3. Moderate FOG (Borderline)
**Files:**
- `eeg_moderate_fog.csv` - Borderline pathology (TAR ~ 1.5-2.0)
- `motion_moderate_fog.csv` - Mild gait disturbance

**Characteristics:**
- Moderate Theta/Alpha Ratio (1.5-2.0)
- Mild frontal theta elevation
- Moderate Freeze Index (1.5-2.5)
- Expected Result: **FOG Probability 40-60%**

## Data Format

### EEG Files
- **Channels (25):** Fp1, Fp2, F7, F3, Fz, F4, F8, T3, C3, Cz, C4, T4, T5, P3, Pz, P4, T6, O1, O2, Fz-Cz, Cz-Pz, Fp1-F3, F3-C3, C3-P3, P3-O1
- **Sampling Rate:** 100 Hz
- **Units:** microvolts (μV)
- **Format:** CSV with header

### Motion Files
- **Channels (3):** AccV (vertical), AccML (medio-lateral), AccAP (antero-posterior)
- **Sampling Rate:** 100 Hz
- **Units:** m/s²
- **Format:** CSV with header

## Usage

### Test with cURL

**1. Test Gait Model (Motion Only):**
```bash
# Convert CSV to JSON array
curl -X POST http://192.168.1.16:8000/api/v1/predict/gait \
  -H "Content-Type: application/json" \
  -d '{
    "motion_data": [[...]], 
    "sampling_rate": 100
  }'
```

**2. Test Fusion Model (EEG + Motion):**
```bash
curl -X POST http://192.168.1.16:8000/api/v1/predict/fusion \
  -H "Content-Type: application/json" \
  -d '{
    "eeg_data": [[...]], 
    "motion_data": [[...]], 
    "sampling_rate": 100
  }'
```

### Test with Python

```python
import pandas as pd
import requests

# Load test data
eeg = pd.read_csv('test_data/eeg_with_fog.csv')
motion = pd.read_csv('test_data/motion_with_fog.csv')

# Convert to lists
eeg_data = eeg.values.tolist()
motion_data = motion.values.tolist()

# Make request
response = requests.post(
    'http://192.168.1.16:8000/api/v1/predict/fusion',
    json={
        'eeg_data': eeg_data,
        'motion_data': motion_data,
        'sampling_rate': 100
    }
)

result = response.json()
print(f"FOG Probability: {result['probability']:.2%}")
print(f"Confidence: {result['confidence']:.2%}")
print(f"TAR: {result['eeg_biomarkers']['theta_alpha_ratio']:.2f}")
```

## Expected Results Summary

| Test Case       | TAR   | Freeze Index | FOG Probability | Interpretation      |
|----------------|-------|--------------|-----------------|---------------------|
| No FOG         | < 1.0 | < 1.0        | < 20%           | Healthy/Normal      |
| Moderate FOG   | 1.5-2.0| 1.5-2.5     | 40-60%          | Borderline/Mild     |
| With FOG       | > 3.0 | > 3.0        | > 70%           | Pathological/Severe |

## Clinical Notes

- **TAR (Theta/Alpha Ratio):** Primary EEG biomarker for PD/FOG
  - Normal: < 1.0
  - Pathological: > 2.0
  
- **Freeze Index:** Motion-based FOG indicator
  - FI = Power(3-8Hz) / Power(0.5-3Hz)
  - Threshold: FI > 2.0 suggests FOG

- **Fusion Model:** Combines deep learning, EEG biomarkers, and Freeze Index with adaptive weighting

## For Demo

**Recommended Flow:**
1. Start with **no_fog** files → Show low probability
2. Then **with_fog** files → Show high probability with biomarker details
3. Finally **moderate_fog** → Show borderline case and model reasoning

**Talking Points:**
- Highlight adaptive fusion weights based on TAR clarity
- Show window-by-window analysis
- Explain clinical biomarker values
- Demonstrate multi-level decision making

---

*Generated: February 5, 2026*
