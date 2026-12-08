import 'package:flutter/foundation.dart';
import 'services/auth_service.dart';
import 'config/api_config.dart';

class DebugHelper {
  static void logAllServiceUrls() {
    debugPrint('=== SERVICE URL VERIFICATION ===');
    debugPrint('API Config Base URL: ${ApiConfig.baseUrl}');
    debugPrint('Environment: ${ApiConfig.environmentName}');
    debugPrint('All services now use centralized ApiConfig');
    debugPrint('================================');
    
    // Print API configuration
    ApiConfig.printApiInfo();
  }

  static void clearAllAppData() async {
    final authService = AuthService();
    await authService.clearAllCache();
    debugPrint('All app data cleared!');
  }
} 