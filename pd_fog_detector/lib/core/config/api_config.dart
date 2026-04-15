/// API configuration constants
class ApiConfig {
  ApiConfig._();

  // Base URL resolution order:
  // 1) --dart-define=API_BASE_URL=... (recommended for ngrok/cloud tunnels)
  // 2) Fallback local LAN URL for development
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.1.64:8000',
  );
  
  // API version
  static const String apiVersion = 'v1';
  
  // Full API base path
  static String get apiBasePath => '$baseUrl/api/$apiVersion';
  
  // Endpoints
  static String get healthEndpoint => '$apiBasePath/health';
  static String get predictGaitEndpoint => '$apiBasePath/predict/gait';
  static String get predictFusionEndpoint => '$apiBasePath/predict/fusion';
  static String get modelInfoEndpoint => '$apiBasePath/model/info';
  static String get authRegisterEndpoint => '$apiBasePath/auth/register';
  static String get authLoginEndpoint => '$apiBasePath/auth/login';
  static String get authLogoutEndpoint => '$apiBasePath/auth/logout';
  static String get authMeEndpoint => '$apiBasePath/user/me';
  static String get historyEndpoint => '$apiBasePath/history';
  
  // Timeouts
  static const Duration connectionTimeout = Duration(seconds: 30);
  static const Duration receiveTimeout = Duration(seconds: 60);
  
  // Retry settings
  static const int maxRetries = 3;
  static const Duration retryDelay = Duration(seconds: 2);
}
