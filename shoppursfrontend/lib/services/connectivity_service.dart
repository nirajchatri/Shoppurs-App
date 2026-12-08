import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../config/api_config.dart';

class ConnectivityService {
  static String get baseUrl => ApiConfig.baseUrl;
  static const Duration timeoutDuration = Duration(seconds: 30);

  // Check if device has internet connection
  static Future<bool> hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('google.com');
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } on SocketException catch (_) {
      return false;
    }
  }

  // Check if API server is reachable
  static Future<bool> isApiServerReachable() async {
    try {
      debugPrint('Checking API server connectivity...');
      final response = await http.get(
        Uri.parse('$baseUrl/health'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ).timeout(timeoutDuration);

      debugPrint('API Health Check Response: ${response.statusCode}');
      debugPrint('API Health Check Body: ${response.body}');

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['success'] == true;
      }
      return false;
    } catch (e) {
      debugPrint('API server not reachable: $e');
      return false;
    }
  }

  // Comprehensive connectivity check
  static Future<ConnectivityStatus> checkConnectivity() async {
    debugPrint('=== CONNECTIVITY CHECK ===');
    
    // Check internet connection
    final hasInternet = await hasInternetConnection();
    debugPrint('Internet Connection: ${hasInternet ? "✅ Available" : "❌ Not Available"}');
    
    if (!hasInternet) {
      return ConnectivityStatus(
        hasInternet: false,
        isApiReachable: false,
        message: 'No internet connection. Please check your network settings.',
      );
    }

    // Check API server
    final isApiReachable = await isApiServerReachable();
    debugPrint('API Server: ${isApiReachable ? "✅ Reachable" : "❌ Not Reachable"}');
    
    if (!isApiReachable) {
      return ConnectivityStatus(
        hasInternet: true,
        isApiReachable: false,
        message: 'Cannot connect to shoppursshop servers. Please try again later.',
      );
    }

    debugPrint('✅ All connectivity checks passed');
    return ConnectivityStatus(
      hasInternet: true,
      isApiReachable: true,
      message: 'Connected successfully',
    );
  }

  // Test specific endpoint
  static Future<bool> testEndpoint(String endpoint) async {
    try {
      debugPrint('Testing endpoint: $baseUrl$endpoint');
      final response = await http.get(
        Uri.parse('$baseUrl$endpoint'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ).timeout(timeoutDuration);

      debugPrint('Endpoint test result: ${response.statusCode}');
      return response.statusCode < 500; // Accept 4xx errors as "reachable"
    } catch (e) {
      debugPrint('Endpoint test failed: $e');
      return false;
    }
  }
}

class ConnectivityStatus {
  final bool hasInternet;
  final bool isApiReachable;
  final String message;

  ConnectivityStatus({
    required this.hasInternet,
    required this.isApiReachable,
    required this.message,
  });

  bool get isFullyConnected => hasInternet && isApiReachable;
} 