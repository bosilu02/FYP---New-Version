import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../config/api_config.dart';

/// Exception types for API errors
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final dynamic data;

  ApiException(this.message, {this.statusCode, this.data});

  @override
  String toString() => 'ApiException: $message (status: $statusCode)';
}

/// Result wrapper for API calls
class ApiResult<T> {
  final T? data;
  final ApiException? error;
  
  bool get isSuccess => error == null;
  bool get isError => error != null;

  ApiResult.success(this.data) : error = null;
  ApiResult.failure(this.error) : data = null;
}

/// Prediction result from API
class PredictionResult {
  final double fogProbability;
  final String fogRisk;
  final double confidence;
  final String predictionType;
  final Map<String, dynamic> details;
  final DateTime timestamp;

  PredictionResult({
    required this.fogProbability,
    required this.fogRisk,
    required this.confidence,
    required this.predictionType,
    required this.details,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  factory PredictionResult.fromJson(Map<String, dynamic> json) {
    final timestampRaw = json['timestamp'];
    final detailsRaw = json['details'];
    return PredictionResult(
      fogProbability: (json['fog_probability'] as num).toDouble(),
      fogRisk: json['fog_risk'] as String,
      confidence: (json['confidence'] as num).toDouble(),
      predictionType: json['prediction_type'] as String,
      details: detailsRaw is Map ? Map<String, dynamic>.from(detailsRaw) : {},
      timestamp: timestampRaw is String ? DateTime.tryParse(timestampRaw) : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'fog_probability': fogProbability,
    'fog_risk': fogRisk,
    'confidence': confidence,
    'prediction_type': predictionType,
    'details': details,
    'timestamp': timestamp.toIso8601String(),
  };
}

/// Authenticated user details
class UserProfile {
  final int id;
  final String email;

  UserProfile({
    required this.id,
    required this.email,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as int,
      email: json['email'] as String,
    );
  }
}

/// Auth token + user profile
class AuthSession {
  final String token;
  final UserProfile user;

  AuthSession({
    required this.token,
    required this.user,
  });

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      token: json['token'] as String,
      user: UserProfile.fromJson(Map<String, dynamic>.from(json['user'] as Map)),
    );
  }
}

/// Health check response
class HealthStatus {
  final String status;
  final bool gaitModelLoaded;
  final bool fusionModelLoaded;
  final String version;

  HealthStatus({
    required this.status,
    required this.gaitModelLoaded,
    required this.fusionModelLoaded,
    required this.version,
  });

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    return HealthStatus(
      status: json['status'] as String,
      gaitModelLoaded: json['gait_model_loaded'] as bool,
      fusionModelLoaded: json['fusion_model_loaded'] as bool,
      version: json['version'] as String,
    );
  }

  bool get isHealthy => status == 'healthy';
  bool get hasAnyModel => gaitModelLoaded || fusionModelLoaded;
}

/// Motion data to send to API
class MotionData {
  final List<double> timestamps;
  final List<double> x;
  final List<double> y;
  final List<double> z;
  final double sampleRate;

  MotionData({
    required this.timestamps,
    required this.x,
    required this.y,
    required this.z,
    this.sampleRate = 100.0,
  });

  Map<String, dynamic> toJson() => {
    'motion_data': {
      'timestamps': timestamps,
      'x': x,
      'y': y,
      'z': z,
      'sample_rate': sampleRate,
    },
  };

  int get length => x.length;
  double get durationSeconds => length / sampleRate;
}

/// API Service for communicating with the backend
class ApiService {
  static ApiService? _instance;
  late final Dio _dio;
  String? _authToken;

  factory ApiService() {
    _instance ??= ApiService._internal();
    return _instance!;
  }

  ApiService._internal() {
    _dio = Dio(BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      connectTimeout: ApiConfig.connectionTimeout,
      receiveTimeout: ApiConfig.receiveTimeout,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ));

    // Add logging interceptor in debug mode
    if (kDebugMode) {
      _dio.interceptors.add(LogInterceptor(
        requestBody: true,
        responseBody: true,
        logPrint: (obj) => debugPrint(obj.toString()),
      ));
    }

    // Add retry interceptor
    _dio.interceptors.add(RetryInterceptor(dio: _dio));
  }

  String? get authToken => _authToken;
  bool get isAuthenticated => _authToken != null && _authToken!.isNotEmpty;

  /// Set or clear bearer token for authenticated requests.
  void setAuthToken(String? token) {
    _authToken = token;
    if (token == null || token.isEmpty) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
  }

  /// Register user and create a session.
  Future<ApiResult<AuthSession>> register({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _dio.post(
        ApiConfig.authRegisterEndpoint,
        data: {
          'email': email,
          'password': password,
        },
      );
      final session = AuthSession.fromJson(_asMap(response.data));
      setAuthToken(session.token);
      return ApiResult.success(session);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Login existing user.
  Future<ApiResult<AuthSession>> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _dio.post(
        ApiConfig.authLoginEndpoint,
        data: {
          'email': email,
          'password': password,
        },
      );
      final session = AuthSession.fromJson(_asMap(response.data));
      setAuthToken(session.token);
      return ApiResult.success(session);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Logout current session.
  Future<ApiResult<void>> logout() async {
    try {
      await _dio.post(ApiConfig.authLogoutEndpoint);
      setAuthToken(null);
      return ApiResult<void>.success(null);
    } on DioException catch (e) {
      return ApiResult<void>.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult<void>.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Fetch currently authenticated user profile.
  Future<ApiResult<UserProfile>> getCurrentUser() async {
    try {
      final response = await _dio.get(ApiConfig.authMeEndpoint);
      final user = UserProfile.fromJson(_asMap(response.data));
      return ApiResult.success(user);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Check API health status
  Future<ApiResult<HealthStatus>> checkHealth() async {
    try {
      final response = await _dio.get(ApiConfig.healthEndpoint);
      final status = HealthStatus.fromJson(response.data);
      return ApiResult.success(status);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Predict FOG using gait data only
  Future<ApiResult<PredictionResult>> predictGait(MotionData motionData) async {
    try {
      final response = await _dio.post(
        ApiConfig.predictGaitEndpoint,
        data: motionData.toJson(),
      );
      final result = PredictionResult.fromJson(response.data);
      return ApiResult.success(result);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Predict FOG using fusion (motion + EEG)
  Future<ApiResult<PredictionResult>> predictFusion({
    required MotionData motionData,
    required File eegFile,
  }) async {
    try {
      final formData = FormData.fromMap({
        'motion_timestamps': motionData.timestamps.join(','),
        'motion_x': motionData.x.join(','),
        'motion_y': motionData.y.join(','),
        'motion_z': motionData.z.join(','),
        'motion_sample_rate': motionData.sampleRate,
        'eeg_file': await MultipartFile.fromFile(
          eegFile.path,
          filename: eegFile.path.split('/').last,
        ),
      });

      final response = await _dio.post(
        ApiConfig.predictFusionEndpoint,
        data: formData,
        options: Options(
          contentType: 'multipart/form-data',
        ),
      );
      
      final result = PredictionResult.fromJson(response.data);
      return ApiResult.success(result);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Fetch cloud history for the logged-in user.
  Future<ApiResult<List<PredictionResult>>> getCloudHistory({int limit = 200}) async {
    try {
      final response = await _dio.get(
        ApiConfig.historyEndpoint,
        queryParameters: {'limit': limit},
      );

      final payload = _asMap(response.data);
      final rawItems = payload['items'];

      if (rawItems is! List) {
        return ApiResult.failure(ApiException('Invalid history response format'));
      }

      final results = rawItems
          .whereType<Map>()
          .map((item) => PredictionResult.fromJson(Map<String, dynamic>.from(item)))
          .toList();

      return ApiResult.success(results);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Save one history entry to cloud for migration/sync purposes.
  Future<ApiResult<void>> uploadHistoryItem(PredictionResult item) async {
    try {
      await _dio.post(
        ApiConfig.historyEndpoint,
        data: item.toJson(),
      );
      return ApiResult<void>.success(null);
    } on DioException catch (e) {
      return ApiResult<void>.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult<void>.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Clear cloud history for current user.
  Future<ApiResult<void>> clearCloudHistory() async {
    try {
      await _dio.delete(ApiConfig.historyEndpoint);
      return ApiResult<void>.success(null);
    } on DioException catch (e) {
      return ApiResult<void>.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult<void>.failure(ApiException('Unexpected error: $e'));
    }
  }

  /// Get model info
  Future<ApiResult<Map<String, dynamic>>> getModelInfo() async {
    try {
      final response = await _dio.get(ApiConfig.modelInfoEndpoint);
      return ApiResult.success(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      return ApiResult.failure(_handleDioError(e));
    } catch (e) {
      return ApiResult.failure(ApiException('Unexpected error: $e'));
    }
  }

  ApiException _handleDioError(DioException e) {
    String message;
    int? statusCode = e.response?.statusCode;

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        message = 'Connection timed out. Please check your internet connection.';
        break;
      case DioExceptionType.connectionError:
        message = 'Cannot connect to server. Please check if the server is running.';
        break;
      case DioExceptionType.badResponse:
        final data = e.response?.data;
        if (data is Map && data.containsKey('detail')) {
          message = data['detail'].toString();
        } else {
          message = 'Server error: ${e.response?.statusCode}';
        }
        break;
      case DioExceptionType.cancel:
        message = 'Request cancelled.';
        break;
      default:
        message = 'Network error: ${e.message}';
    }

    return ApiException(message, statusCode: statusCode, data: e.response?.data);
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    throw ApiException('Invalid server response format');
  }
}

/// Retry interceptor for failed requests
class RetryInterceptor extends Interceptor {
  final Dio dio;
  final int maxRetries;

  RetryInterceptor({required this.dio, this.maxRetries = ApiConfig.maxRetries});

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (_shouldRetry(err)) {
      final requestOptions = err.requestOptions;
      int retryCount = requestOptions.extra['retryCount'] ?? 0;

      if (retryCount < maxRetries) {
        retryCount++;
        requestOptions.extra['retryCount'] = retryCount;
        
        await Future.delayed(ApiConfig.retryDelay * retryCount);
        
        try {
          debugPrint('Retrying request (attempt $retryCount/$maxRetries)');
          final response = await dio.fetch(requestOptions);
          handler.resolve(response);
          return;
        } catch (e) {
          // Continue to error handler
        }
      }
    }
    
    handler.next(err);
  }

  bool _shouldRetry(DioException err) {
    return err.type == DioExceptionType.connectionTimeout ||
           err.type == DioExceptionType.sendTimeout ||
           err.type == DioExceptionType.receiveTimeout ||
           err.type == DioExceptionType.connectionError ||
           (err.response?.statusCode != null && err.response!.statusCode! >= 500);
  }
}
