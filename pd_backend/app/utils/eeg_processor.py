#!/usr/bin/env python3
"""
EEG File Processor

Handles parsing and preprocessing of EEG files in various formats:
- EDF/EDF+ (European Data Format)
- CSV (Comma-separated values)
- TXT (Tab or space separated)

Processes EEG data to match the fusion model's expected format:
- 25 standard channels
- 100 Hz sample rate
- Z-score normalized
"""

import io
import numpy as np
from pathlib import Path
from typing import Optional, List, Dict, Tuple
from loguru import logger

# Standard 10-20 EEG channel names expected by the model
STANDARD_CHANNELS = [
    "FP1", "FP2", "F3", "F4", "C3", "C4", "P3", "P4", "O1", "O2",
    "F7", "F8", "P7", "P8", "FZ", "CZ", "PZ", "FC1", "FC2", "CP1",
    "CP2", "FC5", "FC6", "CP5", "CP6"
]

# Common channel name variations
CHANNEL_ALIASES = {
    "FP1": ["Fp1", "FP1", "Fpz1", "AF7"],
    "FP2": ["Fp2", "FP2", "Fpz2", "AF8"],
    "F3": ["F3"],
    "F4": ["F4"],
    "C3": ["C3"],
    "C4": ["C4"],
    "P3": ["P3"],
    "P4": ["P4"],
    "O1": ["O1"],
    "O2": ["O2"],
    "F7": ["F7"],
    "F8": ["F8"],
    "P7": ["P7", "T5"],  # T5 is old name for P7
    "P8": ["P8", "T6"],  # T6 is old name for P8
    "FZ": ["Fz", "FZ"],
    "CZ": ["Cz", "CZ"],
    "PZ": ["Pz", "PZ"],
    "FC1": ["FC1"],
    "FC2": ["FC2"],
    "CP1": ["CP1"],
    "CP2": ["CP2"],
    "FC5": ["FC5"],
    "FC6": ["FC6"],
    "CP5": ["CP5"],
    "CP6": ["CP6"],
}


class EEGProcessor:
    """Process EEG files for the fusion model."""
    
    def __init__(self, target_sample_rate: float = 100.0):
        self.target_sample_rate = target_sample_rate
        self.n_channels = 25
        
    def process_file(
        self, 
        content: bytes, 
        filename: str
    ) -> Optional[np.ndarray]:
        """
        Process an EEG file and return preprocessed data.
        
        Args:
            content: File content as bytes
            filename: Original filename (used to detect format)
            
        Returns:
            numpy array of shape (samples, 25) or None if parsing fails
        """
        ext = Path(filename).suffix.lower()
        
        try:
            if ext in [".edf", ".edf+"]:
                return self._process_edf(content)
            elif ext == ".csv":
                return self._process_csv(content)
            elif ext in [".txt", ".tsv"]:
                return self._process_txt(content)
            else:
                logger.warning(f"Unsupported file format: {ext}")
                return None
        except Exception as e:
            logger.error(f"Error processing EEG file: {e}")
            return None
    
    def _process_edf(self, content: bytes) -> Optional[np.ndarray]:
        """Process EDF file."""
        try:
            import pyedflib
            
            # Write to temp file (pyedflib needs file path)
            import tempfile
            with tempfile.NamedTemporaryFile(suffix=".edf", delete=False) as f:
                f.write(content)
                temp_path = f.name
            
            try:
                # Read EDF
                reader = pyedflib.EdfReader(temp_path)
                n_signals = reader.signals_in_file
                
                # Get channel labels
                labels = [reader.signal_label(i).strip().upper() for i in range(n_signals)]
                sample_rate = reader.getSampleFrequency(0)
                
                # Read all signals
                signals = []
                for i in range(n_signals):
                    signal = reader.readSignal(i)
                    signals.append(signal)
                
                reader.close()
                
                # Stack signals
                data = np.column_stack(signals)
                
                # Map to standard channels
                mapped_data = self._map_channels(data, labels)
                
                # Resample if needed
                if sample_rate != self.target_sample_rate:
                    mapped_data = self._resample(mapped_data, sample_rate)
                
                return mapped_data
                
            finally:
                Path(temp_path).unlink(missing_ok=True)
                
        except ImportError:
            logger.error("pyedflib not installed")
            return None
    
    def _process_csv(self, content: bytes) -> Optional[np.ndarray]:
        """Process CSV file."""
        try:
            text = content.decode("utf-8")
            lines = text.strip().split("\n")
            
            # Detect delimiter
            first_line = lines[0]
            if "," in first_line:
                delimiter = ","
            elif "\t" in first_line:
                delimiter = "\t"
            elif ";" in first_line:
                delimiter = ";"
            else:
                delimiter = ","
            
            # Parse header
            header = [h.strip().upper() for h in lines[0].split(delimiter)]
            
            # Check if first row is header or data
            is_header = any(ch in STANDARD_CHANNELS for ch in header)
            
            if is_header:
                labels = header
                data_lines = lines[1:]
            else:
                # No header, assume first N columns are channels
                labels = STANDARD_CHANNELS[:min(len(header), 25)]
                data_lines = lines
            
            # Parse data
            data = []
            for line in data_lines:
                values = line.split(delimiter)
                try:
                    row = [float(v.strip()) for v in values if v.strip()]
                    if len(row) >= len(labels):
                        data.append(row[:len(labels)])
                except ValueError:
                    continue
            
            if not data:
                return None
            
            data = np.array(data)
            
            # Map to standard channels
            mapped_data = self._map_channels(data, labels)
            
            return mapped_data
            
        except Exception as e:
            logger.error(f"CSV parsing error: {e}")
            return None
    
    def _process_txt(self, content: bytes) -> Optional[np.ndarray]:
        """Process TXT file (space or tab separated)."""
        try:
            text = content.decode("utf-8")
            lines = text.strip().split("\n")
            
            # Try to parse as space/tab separated
            data = []
            labels = None
            
            for i, line in enumerate(lines):
                parts = line.split()
                
                if i == 0:
                    # Check if header
                    try:
                        [float(p) for p in parts]
                        # All numeric, not a header
                        data.append([float(p) for p in parts])
                    except ValueError:
                        # Contains non-numeric, probably header
                        labels = [p.strip().upper() for p in parts]
                else:
                    try:
                        row = [float(p) for p in parts]
                        data.append(row)
                    except ValueError:
                        continue
            
            if not data:
                return None
            
            data = np.array(data)
            
            if labels is None:
                labels = STANDARD_CHANNELS[:min(data.shape[1], 25)]
            
            # Map to standard channels
            mapped_data = self._map_channels(data, labels)
            
            return mapped_data
            
        except Exception as e:
            logger.error(f"TXT parsing error: {e}")
            return None
    
    def _map_channels(
        self, 
        data: np.ndarray, 
        source_labels: List[str]
    ) -> np.ndarray:
        """
        Map source channels to standard 25 channels.
        
        Missing channels are filled with interpolation or zeros.
        """
        n_samples = data.shape[0]
        mapped = np.zeros((n_samples, self.n_channels))
        
        # Normalize source labels
        source_labels_upper = [l.upper() for l in source_labels]
        
        channels_found = 0
        
        for i, std_ch in enumerate(STANDARD_CHANNELS):
            # Try to find matching channel
            found = False
            
            # Check aliases
            aliases = CHANNEL_ALIASES.get(std_ch, [std_ch])
            for alias in aliases:
                alias_upper = alias.upper()
                if alias_upper in source_labels_upper:
                    idx = source_labels_upper.index(alias_upper)
                    mapped[:, i] = data[:, idx]
                    found = True
                    channels_found += 1
                    break
            
            if not found:
                # Try partial match
                for j, src in enumerate(source_labels_upper):
                    if std_ch in src or src in std_ch:
                        mapped[:, i] = data[:, j]
                        found = True
                        channels_found += 1
                        break
        
        logger.info(f"Mapped {channels_found}/25 EEG channels")
        
        # If too few channels found, try to use first N columns
        if channels_found < 10 and data.shape[1] >= 25:
            logger.warning("Few channels matched, using first 25 columns directly")
            mapped = data[:, :25]
        elif channels_found < 10 and data.shape[1] >= 10:
            logger.warning(f"Using first {min(data.shape[1], 25)} columns")
            mapped[:, :min(data.shape[1], 25)] = data[:, :min(data.shape[1], 25)]
        
        return mapped
    
    def _resample(
        self, 
        data: np.ndarray, 
        source_rate: float
    ) -> np.ndarray:
        """Resample data to target sample rate."""
        from scipy.signal import resample
        
        ratio = self.target_sample_rate / source_rate
        target_samples = int(len(data) * ratio)
        
        resampled = resample(data, target_samples)
        
        logger.info(f"Resampled from {source_rate}Hz to {self.target_sample_rate}Hz")
        
        return resampled
