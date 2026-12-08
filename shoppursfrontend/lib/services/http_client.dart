import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import '../config/api_config.dart';
import 'error_handler.dart';

class HttpClient {
  static String get baseUrl => ApiConfig.baseUrl;
  static const Duration timeoutDuration = Duration(seconds: 30);

  static Uri buildUri(String endpoint) {
    final raw = '$baseUrl$endpoint';
    try {
      return Uri.parse(raw);
    } catch (_) {
      final queryIndex = endpoint.indexOf('?');
      if (queryIndex < 0) {
        return Uri.parse('$baseUrl${Uri.encodeFull(endpoint)}');
      }
      final path = endpoint.substring(0, queryIndex);
      final query = endpoint.substring(queryIndex + 1);
      final encodedQuery = query.split('&').map((pair) {
        final eq = pair.indexOf('=');
        if (eq < 0) return Uri.encodeQueryComponent(pair);
        final key = pair.substring(0, eq);
        final value = pair.substring(eq + 1);
        return '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(value)}';
      }).join('&');
      return Uri.parse('$baseUrl$path?$encodedQuery');
    }
  }

  static http.Client _client = http.Client();
  static BuildContext? _context;

  // Configure HTTP client for mobile
  static void configureClient() {
    _client = http.Client();
  }

  // Set context for error handling
  static void setContext(BuildContext context) {
    _context = context;
    ErrorHandler.setContext(context);
  }

  // GET request with proper error handling
  static Future<Map<String, dynamic>> get(
    String endpoint, {
    Map<String, String>? headers,
    String? token,
    BuildContext? context,
  }) async {
    final uri = buildUri(endpoint);
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ...?headers,
    };

    if (token != null) {
      requestHeaders['Authorization'] = 'Bearer $token';
    }

    debugPrint('Making GET request to: $uri');
    
    try {
      final response = await _client
          .get(uri, headers: requestHeaders)
          .timeout(timeoutDuration);
      
      debugPrint('Response status: ${response.statusCode}');
      debugPrint('Response body: ${response.body}');
      
      // Use ErrorHandler to process response
      return ErrorHandler.handleHttpResponse(
        response,
        endpoint,
        context: context ?? _context,
      );
    } catch (error) {
      debugPrint('Error in GET request: $error');
      
      // Use ErrorHandler to handle network errors
      return await ErrorHandler.handleNetworkError(
        error,
        endpoint,
        context: context ?? _context,
      );
    }
  }

  // POST request with proper error handling
  static Future<Map<String, dynamic>> post(
    String endpoint, {
    Map<String, String>? headers,
    String? token,
    Map<String, dynamic>? body,
    BuildContext? context,
  }) async {
    final uri = buildUri(endpoint);
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ...?headers,
    };

    if (token != null) {
      requestHeaders['Authorization'] = 'Bearer $token';
    }

    debugPrint('Making POST request to: $uri');
    if (body != null) {
      debugPrint('Request body: ${jsonEncode(body)}');
    }
    
    try {
      final response = await _client
          .post(
            uri,
            headers: requestHeaders,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(timeoutDuration);
      
      debugPrint('Response status: ${response.statusCode}');
      debugPrint('Response body: ${response.body}');
      
      // Use ErrorHandler to process response
      return ErrorHandler.handleHttpResponse(
        response,
        endpoint,
        context: context ?? _context,
      );
    } catch (error) {
      debugPrint('Error in POST request: $error');
      
      // Use ErrorHandler to handle network errors
      return await ErrorHandler.handleNetworkError(
        error,
        endpoint,
        context: context ?? _context,
      );
    }
  }

  // PUT request with proper error handling
  static Future<Map<String, dynamic>> put(
    String endpoint, {
    Map<String, String>? headers,
    String? token,
    Map<String, dynamic>? body,
    BuildContext? context,
  }) async {
    final uri = buildUri(endpoint);
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ...?headers,
    };

    if (token != null) {
      requestHeaders['Authorization'] = 'Bearer $token';
    }

    debugPrint('Making PUT request to: $uri');
    
    try {
      final response = await _client
          .put(
            uri,
            headers: requestHeaders,
            body: body != null ? jsonEncode(body) : null,
          )
          .timeout(timeoutDuration);
      
      debugPrint('Response status: ${response.statusCode}');
      debugPrint('Response body: ${response.body}');
      
      // Use ErrorHandler to process response
      return ErrorHandler.handleHttpResponse(
        response,
        endpoint,
        context: context ?? _context,
      );
    } catch (error) {
      debugPrint('Error in PUT request: $error');
      
      // Use ErrorHandler to handle network errors
      return await ErrorHandler.handleNetworkError(
        error,
        endpoint,
        context: context ?? _context,
      );
    }
  }

  // DELETE request with proper error handling
  static Future<Map<String, dynamic>> delete(
    String endpoint, {
    Map<String, String>? headers,
    String? token,
    BuildContext? context,
  }) async {
    final uri = buildUri(endpoint);
    final requestHeaders = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      ...?headers,
    };

    if (token != null) {
      requestHeaders['Authorization'] = 'Bearer $token';
    }

    debugPrint('Making DELETE request to: $uri');
    
    try {
      final response = await _client
          .delete(uri, headers: requestHeaders)
          .timeout(timeoutDuration);
      
      debugPrint('Response status: ${response.statusCode}');
      debugPrint('Response body: ${response.body}');
      
      // Use ErrorHandler to process response
      return ErrorHandler.handleHttpResponse(
        response,
        endpoint,
        context: context ?? _context,
      );
    } catch (error) {
      debugPrint('Error in DELETE request: $error');
      
      // Use ErrorHandler to handle network errors
      return await ErrorHandler.handleNetworkError(
        error,
        endpoint,
        context: context ?? _context,
      );
    }
  }

  // Close the client
  static void close() {
    _client.close();
  }
} 