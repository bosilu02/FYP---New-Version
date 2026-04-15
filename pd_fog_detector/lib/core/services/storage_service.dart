import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import 'api_service.dart';

/// Storage service for app settings and prediction history.
///
/// - Guest mode: history is served from local Hive storage.
/// - Logged-in mode: history is served from backend database.
class StorageService {
  static const String _historyBoxName = 'prediction_history';
  static const String _settingsBoxName = 'settings';
  static const String _authTokenKey = 'auth_token';
  static const String _userEmailKey = 'user_email';
  static const String _userIdKey = 'user_id';
  static const int _maxHistoryItems = 100;

  final ApiService _apiService = ApiService();

  Box<String>? _historyBox;
  Box<dynamic>? _settingsBox;

  static StorageService? _instance;

  factory StorageService() {
    _instance ??= StorageService._internal();
    return _instance!;
  }

  StorageService._internal();

  /// Initialize storage
  Future<void> init() async {
    if (_historyBox != null && _settingsBox != null) {
      _apiService.setAuthToken(authToken);
      return;
    }

    _historyBox = await Hive.openBox<String>(_historyBoxName);
    _settingsBox = await Hive.openBox<dynamic>(_settingsBoxName);
    _apiService.setAuthToken(authToken);
  }

  /// Save a prediction result
  Future<void> savePrediction(PredictionResult result) async {
    await _saveLocalPrediction(result);
  }

  Future<void> _saveLocalPrediction(PredictionResult result) async {
    if (_historyBox == null) await init();

    final key = result.timestamp.millisecondsSinceEpoch.toString();
    await _historyBox!.put(key, jsonEncode(result.toJson()));

    // Trim old entries if needed
    if (_historyBox!.length > _maxHistoryItems) {
      _historyBox!.keys.toList()
        ..sort()
        ..take(_historyBox!.length - _maxHistoryItems)
            .forEach((k) => _historyBox!.delete(k));
    }
  }

  /// Get all predictions sorted by date (newest first).
  ///
  /// Logged-in users read from cloud history first.
  Future<List<PredictionResult>> getHistory() async {
    if (_historyBox == null || _settingsBox == null) await init();

    if (isLoggedIn) {
      final cloudResult = await _apiService.getCloudHistory();
      if (cloudResult.isSuccess && cloudResult.data != null) {
        final localHistory = await _getLocalHistory();
        return _mergeHistory(cloudResult.data!, localHistory);
      }
    }

    return _getLocalHistory();
  }

  List<PredictionResult> _mergeHistory(
    List<PredictionResult> cloudHistory,
    List<PredictionResult> localHistory,
  ) {
    // Use a deterministic fingerprint so duplicate local/cloud entries collapse.
    final merged = <String, PredictionResult>{};

    for (final item in cloudHistory) {
      merged[_historyFingerprint(item)] = item;
    }
    for (final item in localHistory) {
      merged.putIfAbsent(_historyFingerprint(item), () => item);
    }

    final values = merged.values.toList();
    values.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return values;
  }

  String _historyFingerprint(PredictionResult item) {
    return '${item.timestamp.toIso8601String()}|'
        '${item.predictionType}|'
        '${item.fogProbability.toStringAsFixed(6)}|'
        '${item.confidence.toStringAsFixed(6)}';
  }

  Future<List<PredictionResult>> _getLocalHistory() async {
    if (_historyBox == null) await init();

    final results = <PredictionResult>[];
    
    for (final key in _historyBox!.keys) {
      final json = _historyBox!.get(key);
      if (json != null) {
        try {
          final data = jsonDecode(json);
          results.add(PredictionResult(
            fogProbability: (data['fog_probability'] as num).toDouble(),
            fogRisk: data['fog_risk'] as String,
            confidence: (data['confidence'] as num).toDouble(),
            predictionType: data['prediction_type'] as String,
            details: data['details'] as Map<String, dynamic>? ?? {},
            timestamp: DateTime.parse(data['timestamp'] as String),
          ));
        } catch (e) {
          // Skip invalid entries
        }
      }
    }

    // Sort newest first
    results.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    
    return results;
  }

  /// Upload existing local history to cloud after login.
  Future<bool> migrateLocalHistoryToCloud() async {
    if (_historyBox == null || _settingsBox == null) await init();
    if (!isLoggedIn) return false;

    final localHistory = await _getLocalHistory();
    if (localHistory.isEmpty) return true;

    int failedUploads = 0;
    // Oldest-first upload keeps history ordering natural on first migration.
    for (final item in localHistory.reversed) {
      final result = await _apiService.uploadHistoryItem(item);
      if (result.isError) {
        failedUploads += 1;
      }
    }

    if (failedUploads == 0) {
      await _historyBox!.clear();
      return true;
    }

    return false;
  }

  /// Get predictions for a specific date range
  Future<List<PredictionResult>> getHistoryRange(
    DateTime start,
    DateTime end,
  ) async {
    final all = await getHistory();
    return all.where((p) => 
      p.timestamp.isAfter(start) && p.timestamp.isBefore(end)
    ).toList();
  }

  /// Get statistics
  Future<Map<String, dynamic>> getStats() async {
    final history = await getHistory();
    
    if (history.isEmpty) {
      return {
        'total': 0,
        'avgProbability': 0.0,
        'highRiskCount': 0,
        'lastAssessment': null,
      };
    }

    final avgProb = history.map((p) => p.fogProbability).reduce((a, b) => a + b) 
        / history.length;
    final highRisk = history.where((p) => p.fogProbability >= 0.5).length;

    return {
      'total': history.length,
      'avgProbability': avgProb,
      'highRiskCount': highRisk,
      'lastAssessment': history.first.timestamp,
    };
  }

  /// Clear all history
  Future<void> clearHistory() async {
    if (_historyBox == null || _settingsBox == null) await init();

    if (isLoggedIn) {
      await _apiService.clearCloudHistory();
    }

    await _historyBox!.clear();
  }

  /// Settings methods
  Future<void> setSetting(String key, dynamic value) async {
    if (_settingsBox == null) await init();
    await _settingsBox!.put(key, value);
  }

  T? getSetting<T>(String key, {T? defaultValue}) {
    return _settingsBox?.get(key, defaultValue: defaultValue) as T?;
  }

  bool get hasCompletedOnboarding => 
      getSetting<bool>('completed_onboarding') ?? false;

  Future<void> setOnboardingComplete() async {
    await setSetting('completed_onboarding', true);
  }

  String? get authToken => getSetting<String>(_authTokenKey);
  String? get userEmail => getSetting<String>(_userEmailKey);
  int? get userId => getSetting<int>(_userIdKey);
  bool get isLoggedIn => (authToken?.isNotEmpty ?? false);

  Future<void> saveAuthSession(AuthSession session) async {
    if (_settingsBox == null) await init();

    await _settingsBox!.put(_authTokenKey, session.token);
    await _settingsBox!.put(_userEmailKey, session.user.email);
    await _settingsBox!.put(_userIdKey, session.user.id);
    _apiService.setAuthToken(session.token);
  }

  Future<void> clearAuthSession({bool revokeRemoteSession = true}) async {
    if (_settingsBox == null) await init();

    if (revokeRemoteSession && isLoggedIn) {
      await _apiService.logout();
    }

    await _settingsBox!.delete(_authTokenKey);
    await _settingsBox!.delete(_userEmailKey);
    await _settingsBox!.delete(_userIdKey);
    _apiService.setAuthToken(null);
  }

  /// Verify persisted token and clean it up if invalid.
  Future<bool> refreshSession() async {
    if (_settingsBox == null) await init();
    if (!isLoggedIn) return false;

    final response = await _apiService.getCurrentUser();
    if (response.isSuccess && response.data != null) {
      await _settingsBox!.put(_userEmailKey, response.data!.email);
      await _settingsBox!.put(_userIdKey, response.data!.id);
      return true;
    }

    await clearAuthSession(revokeRemoteSession: false);
    return false;
  }

  String get serverUrl => 
      getSetting<String>('server_url') ?? 'http://localhost:8000';

  Future<void> setServerUrl(String url) async {
    await setSetting('server_url', url);
  }
}
