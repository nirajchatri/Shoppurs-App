import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'auth_service.dart';
import 'http_client.dart';

class StoreCatalogService {
  final AuthService _authService = AuthService();

  MediaType _mediaTypeForPath(String filePath) {
    final extension = filePath.split('.').last.toLowerCase();
    switch (extension) {
      case 'png':
        return MediaType('image', 'png');
      case 'gif':
        return MediaType('image', 'gif');
      case 'webp':
        return MediaType('image', 'webp');
      case 'jpg':
      case 'jpeg':
      default:
        return MediaType('image', 'jpeg');
    }
  }

  Future<Map<String, dynamic>> _sendMultipart({
    required String method,
    required String endpoint,
    required Map<String, String> fields,
    String? fileField,
    File? imageFile,
  }) async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        return {
          'success': false,
          'message': 'Please login to continue',
        };
      }

      final request = http.MultipartRequest(
        method,
        Uri.parse('${HttpClient.baseUrl}$endpoint'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields.addAll(fields);

      if (imageFile != null && fileField != null) {
        request.files.add(
          await http.MultipartFile.fromPath(
            fileField,
            imageFile.path,
            filename: imageFile.path.split('/').last,
            contentType: _mediaTypeForPath(imageFile.path),
          ),
        );
      }

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      Map<String, dynamic> data;
      try {
        data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
      } catch (_) {
        debugPrint(
          'Store catalog save non-JSON (${response.statusCode}): ${response.body}',
        );
        return {
          'success': false,
          'message':
              'Unable to save changes (server ${response.statusCode}). Please try again.',
        };
      }

      if ((response.statusCode == 200 || response.statusCode == 201) &&
          data['success'] == true) {
        return {
          'success': true,
          'data': data['data'],
          'message': data['message'] ?? 'Saved successfully',
        };
      }

      return {
        'success': false,
        'message': data['message'] ?? 'Failed to save changes',
      };
    } catch (e) {
      debugPrint('Store catalog save error: $e');
      return {
        'success': false,
        'message': 'Unable to save changes. Please try again.',
      };
    }
  }

  Future<Map<String, dynamic>> createCategory({
    required String categoryName,
    required File imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'POST',
      endpoint: '/api/admin/add-category',
      fields: {
        'categoryName': categoryName,
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'catImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> updateCategory({
    required int categoryId,
    required String categoryName,
    File? imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'PUT',
      endpoint: '/api/admin/edit-category/$categoryId',
      fields: {
        'categoryName': categoryName,
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'catImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> createSubCategory({
    required String subCategoryName,
    required int categoryId,
    required File imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'POST',
      endpoint: '/api/admin/add-subcategory',
      fields: {
        'subCategoryName': subCategoryName,
        'categoryId': categoryId.toString(),
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'subCatImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> updateSubCategory({
    required int subCategoryId,
    required String subCategoryName,
    required int categoryId,
    File? imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'PUT',
      endpoint: '/api/admin/edit-subcategory/$subCategoryId',
      fields: {
        'subCategoryName': subCategoryName,
        'categoryId': categoryId.toString(),
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'subCatImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> createBrand({
    required String brandName,
    required File imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'POST',
      endpoint: '/api/admin/add-brand',
      fields: {
        'brandName': brandName,
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'brandImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> updateBrand({
    required int brandId,
    required String brandName,
    File? imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'PUT',
      endpoint: '/api/admin/edit-brand/$brandId',
      fields: {
        'brandName': brandName,
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'brandImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> createAdvertisement({
    required File imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'POST',
      endpoint: '/api/admin/add-advertisement',
      fields: {
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'adImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> updateAdvertisement({
    required int advertisementId,
    File? imageFile,
    bool isShow = true,
  }) {
    return _sendMultipart(
      method: 'PUT',
      endpoint: '/api/admin/edit-advertisement/$advertisementId',
      fields: {
        'isShow': isShow ? '1' : '0',
      },
      fileField: 'adImage',
      imageFile: imageFile,
    );
  }

  Future<Map<String, dynamic>> fetchStoreDetails() async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        return {
          'success': false,
          'message': 'Please login to continue',
        };
      }

      final result = await HttpClient.get(
        '/api/settings/store-details',
        token: token,
      );

      if (result['success'] == true) {
        return {
          'success': true,
          'data': Map<String, dynamic>.from(result['data'] ?? {}),
          'message': 'Store details loaded successfully',
        };
      }
      return result;
    } catch (e) {
      debugPrint('Fetch store details error: $e');
      return {
        'success': false,
        'message': 'Unable to load store details. Please try again.',
      };
    }
  }

  Future<Map<String, dynamic>> updateStoreDetails({
    required String storeName,
    required String storeTagline,
    required String deliveringTime,
  }) async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        return {
          'success': false,
          'message': 'Please login to continue',
        };
      }

      final response = await http.put(
        Uri.parse('${HttpClient.baseUrl}/api/admin/store-details'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'storeName': storeName,
          'storeTagline': storeTagline,
          'deliveringTime': deliveringTime,
        }),
      );
      Map<String, dynamic> data;
      try {
        data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
      } catch (_) {
        debugPrint('Update store details non-JSON response (${response.statusCode}): ${response.body}');
        return {
          'success': false,
          'message': 'Unable to update store details (server ${response.statusCode}). Please try again.',
        };
      }
      if (response.statusCode == 200 && data['success'] == true) {
        return {
          'success': true,
          'data': data['data'],
          'message': data['message'] ?? 'Store details updated',
        };
      }
      return {
        'success': false,
        'message': data['message'] ?? 'Failed to update store details',
      };
    } catch (e) {
      debugPrint('Update store details error: $e');
      return {
        'success': false,
        'message': 'Unable to update store details. Please try again.',
      };
    }
  }

  Future<Map<String, dynamic>> updateStoreVisibility({
    required bool showStoreCategory,
    required bool showStoreSubcategory,
    required bool showStoreBrands,
    required bool showStoreAdvertisement,
    required bool showStoreDetails,
  }) async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        return {
          'success': false,
          'message': 'Please login to continue',
        };
      }

      final response = await http.put(
        Uri.parse('${HttpClient.baseUrl}/api/admin/store-visibility'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'showStoreCategory': showStoreCategory,
          'showStoreSubcategory': showStoreSubcategory,
          'showStoreBrands': showStoreBrands,
          'showStoreAdvertisement': showStoreAdvertisement,
          'showStoreDetails': showStoreDetails,
        }),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data['success'] == true) {
        return {
          'success': true,
          'data': data['data'],
          'message': data['message'] ?? 'Visibility updated',
        };
      }
      return {
        'success': false,
        'message': data['message'] ?? 'Failed to update visibility',
      };
    } catch (e) {
      debugPrint('Update store visibility error: $e');
      return {
        'success': false,
        'message': 'Unable to update visibility. Please try again.',
      };
    }
  }
}
