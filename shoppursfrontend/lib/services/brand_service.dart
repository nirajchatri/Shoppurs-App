import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import 'http_client.dart';

class BrandService {
  final AuthService _authService = AuthService();

  Future<Map<String, dynamic>> getBrands({
    BuildContext? context,
    bool includeHidden = false,
  }) async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        return {
          'success': false,
          'message': 'Please login to continue',
        };
      }

      if (context != null && !context.mounted) {
        return {
          'success': false,
          'message': 'Request cancelled',
        };
      }
      final result = await HttpClient.get(
        '/api/settings/brands${includeHidden ? '?includeHidden=true' : ''}',
        token: token,
        context: context,
      );

      if (result['success'] == true) {
        return {
          'success': true,
          'data': List<Map<String, dynamic>>.from(result['data'] ?? []),
          'message': 'Brands loaded successfully',
        };
      } else {
        return result; // Error already handled by ErrorHandler
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Unable to load brands. Please try again.',
      };
    }
  }
} 
