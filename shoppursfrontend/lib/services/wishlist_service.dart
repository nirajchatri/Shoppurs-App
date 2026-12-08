import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/product_model.dart';

class WishlistService {
  static const _key = 'wishlist_items';

  Future<List<Map<String, dynamic>>> getItems() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<bool> isSaved(int productId) async {
    final items = await getItems();
    return items.any((item) => item['id'] == productId);
  }

  Future<bool> toggle(Product product) async {
    final items = await getItems();
    final index = items.indexWhere((item) => item['id'] == product.id);
    if (index >= 0) {
      items.removeAt(index);
      await _save(items);
      return false;
    }
    items.insert(0, {
      'id': product.id,
      'name': product.name,
      'sp': product.sp,
      'mrp': product.mrp,
      'image': product.image1,
    });
    await _save(items);
    return true;
  }

  Future<void> remove(int productId) async {
    final items = await getItems();
    items.removeWhere((item) => item['id'] == productId);
    await _save(items);
  }

  Future<void> _save(List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(items));
  }
}
