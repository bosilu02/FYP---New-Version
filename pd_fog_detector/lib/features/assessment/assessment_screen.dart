import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../core/theme/app_colors.dart';
import '../../core/router/app_router.dart';
import '../../core/services/api_service.dart';
import '../../core/services/motion_service.dart';
import '../../core/services/storage_service.dart';
import 'widgets/motion_visualizer.dart';
import 'widgets/recording_progress.dart';

class AssessmentScreen extends StatefulWidget {
  const AssessmentScreen({super.key});

  @override
  State<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends State<AssessmentScreen> {
  final MotionService _motionService = MotionService();
  final ApiService _apiService = ApiService();
  final StorageService _storageService = StorageService();
  
  bool _useFusion = false;
  bool _argsInitialized = false;
  File? _eegFile;
  
  AssessmentState _state = AssessmentState.ready;
  String _statusMessage = 'Position your phone and tap Start';
  double _progress = 0.0;
  
  Timer? _progressTimer;
  StreamSubscription? _motionSubscription;
  
  // Required recording duration (seconds)
  static const double requiredDuration = 10.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    
    // Only read arguments once
    if (!_argsInitialized) {
      final args = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      if (args != null) {
        setState(() {
          _useFusion = args['useFusion'] ?? false;
          _argsInitialized = true;
        });
        debugPrint('Assessment mode: ${_useFusion ? "FUSION (with EEG)" : "GAIT ONLY"}');
      }
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _motionSubscription?.cancel();
    _motionService.stopCollection();
    super.dispose();
  }

  Future<void> _startRecording() async {
    // Request motion permission
    final status = await Permission.sensors.request();
    if (status.isDenied) {
      _showError('Motion sensor permission is required');
      return;
    }

    setState(() {
      _state = AssessmentState.countdown;
      _statusMessage = 'Get ready...';
      _progress = 0.0;
    });

    // Countdown
    for (int i = 3; i > 0; i--) {
      setState(() => _statusMessage = 'Starting in $i...');
      await Future.delayed(const Duration(seconds: 1));
    }

    setState(() {
      _state = AssessmentState.recording;
      _statusMessage = 'Recording... Keep walking normally';
    });

    // Start motion collection
    await _motionService.startCollection();

    // Start progress timer
    _progressTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final collected = _motionService.collectedDuration;
      setState(() {
        _progress = (collected / requiredDuration).clamp(0.0, 1.0);
      });

      if (collected >= requiredDuration) {
        timer.cancel();
        _finishRecording();
      }
    });

    // Subscribe to motion data for visualization
    _motionSubscription = _motionService.dataStream.listen((data) {
      // Visualization will update from stream
    });
  }

  void _stopRecording() {
    _progressTimer?.cancel();
    _motionSubscription?.cancel();
    _motionService.stopCollection();
    
    setState(() {
      _state = AssessmentState.ready;
      _statusMessage = 'Recording stopped';
      _progress = 0.0;
    });
  }

  Future<void> _finishRecording() async {
    _progressTimer?.cancel();
    _motionSubscription?.cancel();
    _motionService.stopCollection();

    setState(() {
      _state = AssessmentState.analyzing;
      _statusMessage = 'Analyzing your gait pattern...';
    });

    try {
      final bufferData = _motionService.getBufferData();
      
      final motionData = MotionData(
        timestamps: bufferData.timestamps,
        x: bufferData.x,
        y: bufferData.y,
        z: bufferData.z,
      );

      ApiResult<PredictionResult> result;

      if (_useFusion && _eegFile != null) {
        result = await _apiService.predictFusion(
          motionData: motionData,
          eegFile: _eegFile!,
        );
      } else {
        result = await _apiService.predictGait(motionData);
      }

      if (result.isSuccess && result.data != null) {
        // Save to history
        await _storageService.savePrediction(result.data!);
        
        if (mounted) {
          Navigator.pushReplacementNamed(
            context,
            AppRouter.results,
            arguments: result.data!.toJson(),
          );
        }
      } else {
        _showError(result.error?.message ?? 'Analysis failed');
        setState(() {
          _state = AssessmentState.ready;
          _statusMessage = 'Try again';
        });
      }
    } catch (e) {
      _showError('Error: $e');
      setState(() {
        _state = AssessmentState.ready;
        _statusMessage = 'Try again';
      });
    }
  }

  Future<void> _pickEegFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['edf', 'csv', 'txt'],
    );

    if (result != null && result.files.single.path != null) {
      setState(() {
        _eegFile = File(result.files.single.path!);
      });
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_useFusion ? 'Fusion Assessment' : 'Gait Assessment'),
        leading: _state == AssessmentState.ready
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              )
            : null,
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    // Instructions Card
                    _buildInstructionsCard(),
                    
                    const SizedBox(height: 24),
                    
                    // EEG File Selection (if fusion mode)
                    if (_useFusion) ...[
                      _buildEegSelector(),
                      const SizedBox(height: 24),
                    ],
                    
                    // Motion Visualizer
                    _buildMotionVisualizer(),
                    
                    const SizedBox(height: 24),
                    
                    // Progress
                    if (_state == AssessmentState.recording)
                      RecordingProgress(
                        progress: _progress,
                        duration: requiredDuration,
                      ),
                  ],
                ),
              ),
            ),
            
            // Bottom Action
            _buildBottomAction(),
          ],
        ),
      ),
    );
  }

  Widget _buildInstructionsCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(
            _state == AssessmentState.analyzing
                ? Icons.psychology_rounded
                : Icons.directions_walk_rounded,
            size: 48,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          Text(
            _statusMessage,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          if (_state == AssessmentState.ready) ...[
            const SizedBox(height: 12),
            Text(
              'Attach your phone to your lower back with the screen facing outward. '
              'Walk naturally for ${requiredDuration.toInt()} seconds.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          if (_state == AssessmentState.analyzing) ...[
            const SizedBox(height: 20),
            const CircularProgressIndicator(),
          ],
        ],
      ),
    );
  }

  Widget _buildEegSelector() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.upload_file_rounded,
                color: AppColors.secondary,
              ),
              const SizedBox(width: 8),
              Text(
                'EEG Data File',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_eegFile != null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.successLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: AppColors.success, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _eegFile!.path.split('/').last,
                      style: TextStyle(color: AppColors.success),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: AppColors.textSecondary),
                    onPressed: () => setState(() => _eegFile = null),
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: _pickEegFile,
              icon: const Icon(Icons.add),
              label: const Text('Select EEG File'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Supported formats: EDF, CSV, TXT',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMotionVisualizer() {
    return Container(
      height: 200,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: MotionVisualizer(
        motionService: _motionService,
        isRecording: _state == AssessmentState.recording,
      ),
    );
  }

  Widget _buildBottomAction() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          height: 56,
          child: _buildActionButton(),
        ),
      ),
    );
  }

  Widget _buildActionButton() {
    switch (_state) {
      case AssessmentState.ready:
        final canStart = !_useFusion || _eegFile != null;
        return ElevatedButton.icon(
          onPressed: canStart ? _startRecording : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Start Recording'),
          style: ElevatedButton.styleFrom(
            backgroundColor: canStart ? AppColors.primary : AppColors.textTertiary,
          ),
        );
      
      case AssessmentState.countdown:
        return ElevatedButton(
          onPressed: null,
          child: const Text('Get Ready...'),
        );
      
      case AssessmentState.recording:
        return ElevatedButton.icon(
          onPressed: _stopRecording,
          icon: const Icon(Icons.stop_rounded),
          label: const Text('Stop Recording'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.error,
          ),
        );
      
      case AssessmentState.analyzing:
        return ElevatedButton(
          onPressed: null,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(Colors.white),
                ),
              ),
              SizedBox(width: 12),
              Text('Analyzing...'),
            ],
          ),
        );
    }
  }
}

enum AssessmentState {
  ready,
  countdown,
  recording,
  analyzing,
}
