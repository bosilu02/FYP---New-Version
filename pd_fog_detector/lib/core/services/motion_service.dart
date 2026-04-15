import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Accelerometer data point
class AccelerometerDataPoint {
  final double x;
  final double y;
  final double z;
  final double timestamp;

  AccelerometerDataPoint({
    required this.x,
    required this.y,
    required this.z,
    required this.timestamp,
  });

  double get magnitude => sqrt(x * x + y * y + z * z);
}

/// Motion data collection service
/// 
/// Collects accelerometer data from iPhone sensors at ~100Hz
/// Processes and buffers data for FOG prediction
class MotionService {
  static MotionService? _instance;
  
  StreamSubscription<AccelerometerEvent>? _subscription;
  final List<AccelerometerDataPoint> _buffer = [];
  final StreamController<List<AccelerometerDataPoint>> _dataController = 
      StreamController.broadcast();
  
  bool _isCollecting = false;
  double _startTime = 0;
  
  // Target sample rate (Hz)
  static const double targetSampleRate = 100.0;
  // Minimum samples needed for prediction (2.5 seconds)
  static const int minSamples = 250;
  // Maximum buffer size (10 seconds)
  static const int maxBufferSize = 1000;

  factory MotionService() {
    _instance ??= MotionService._internal();
    return _instance!;
  }

  MotionService._internal();

  /// Stream of collected data points
  Stream<List<AccelerometerDataPoint>> get dataStream => _dataController.stream;

  /// Whether data collection is active
  bool get isCollecting => _isCollecting;

  /// Current buffer size
  int get bufferSize => _buffer.length;

  /// Whether we have enough data for prediction
  bool get hasEnoughData => _buffer.length >= minSamples;

  /// Duration of collected data in seconds
  double get collectedDuration => _buffer.length / targetSampleRate;

  /// Start collecting motion data
  Future<void> startCollection() async {
    if (_isCollecting) return;
    
    _buffer.clear();
    _startTime = DateTime.now().millisecondsSinceEpoch / 1000.0;
    _isCollecting = true;

    // Subscribe to raw accelerometer (includes gravity - matches training data!)
    // Training data from waist-mounted sensors includes gravity component
    _subscription = accelerometerEventStream(
      samplingPeriod: Duration(microseconds: (1000000 / targetSampleRate).round()),
    ).listen(
      _onAccelerometerData,
      onError: (error) {
        debugPrint('Accelerometer error: $error');
      },
    );

    debugPrint('Motion collection started');
  }

  /// Stop collecting motion data
  void stopCollection() {
    _subscription?.cancel();
    _subscription = null;
    _isCollecting = false;
    debugPrint('Motion collection stopped. Buffer size: ${_buffer.length}');
  }

  /// Clear the data buffer
  void clearBuffer() {
    _buffer.clear();
  }

  /// Get current buffer data as lists
  ({List<double> timestamps, List<double> x, List<double> y, List<double> z}) 
      getBufferData() {
    final timestamps = <double>[];
    final x = <double>[];
    final y = <double>[];
    final z = <double>[];

    for (final point in _buffer) {
      timestamps.add(point.timestamp);
      x.add(point.x);
      y.add(point.y);
      z.add(point.z);
    }

    return (timestamps: timestamps, x: x, y: y, z: z);
  }

  /// Get the last N samples
  List<AccelerometerDataPoint> getLastSamples(int n) {
    if (_buffer.length <= n) return List.from(_buffer);
    return _buffer.sublist(_buffer.length - n);
  }

  void _onAccelerometerData(AccelerometerEvent event) {
    final timestamp = DateTime.now().millisecondsSinceEpoch / 1000.0 - _startTime;
    
    // Map iPhone axes to training data axes:
    // Training: AccV (Vertical), AccML (Medio-Lateral), AccAP (Antero-Posterior)
    // iPhone held vertically: Y=up/down (V), X=left/right (ML), Z=forward/back (AP)
    // When phone at waist (screen out): -Y=V, X=ML, -Z=AP
    final point = AccelerometerDataPoint(
      x: -event.y,  // Vertical (gravity axis)
      y: event.x,   // Medio-Lateral
      z: -event.z,  // Antero-Posterior  
      timestamp: timestamp,
    );

    _buffer.add(point);

    // Trim buffer if too large
    if (_buffer.length > maxBufferSize) {
      _buffer.removeRange(0, _buffer.length - maxBufferSize);
    }

    // Emit data stream update
    _dataController.add(List.from(_buffer));
  }

  /// Dispose the service
  void dispose() {
    stopCollection();
    _dataController.close();
  }
}
