import '../config/api_config.dart';
import '../models/product_model.dart';

int? parseInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.round();
  return int.tryParse(value.toString());
}

int parseCount(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.round();
  final asInt = int.tryParse(value.toString().trim());
  if (asInt != null) return asInt;
  final asDouble = double.tryParse(value.toString().trim());
  if (asDouble != null) return asDouble.round();
  return fallback;
}

/// Removes EMP- prefix from order numbers (employee orders use CREATED_BY).
String formatOrderNumber(dynamic value) {
  final text = (value ?? '').toString().trim();
  if (text.toUpperCase().startsWith('EMP-')) {
    return text.substring(4);
  }
  return text;
}

double parseDouble(dynamic value, {double fallback = 0}) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? fallback;
}

String formatMoney(dynamic value) => parseDouble(value).toStringAsFixed(2);

double orderItemLineTotal(dynamic item) {
  if (item is! Map) return 0;
  if (item['TOTAL_PRICE'] != null && item['TOTAL_PRICE'].toString().trim().isNotEmpty) {
    return parseDouble(item['TOTAL_PRICE']);
  }
  final rate = parseDouble(item['UNIT_PRICE'] ?? item['PROD_SP']);
  final quantity = parseDouble(item['QUANTITY']);
  final unitValue = parseUnitValue(item['PU_PROD_UNIT_VALUE']);
  if (unitValue <= 0) return rate * quantity;
  return rate * (quantity / unitValue);
}

double orderItemsTotal(List<dynamic> items) {
  var total = 0.0;
  for (final item in items) {
    total += orderItemLineTotal(item);
  }
  return total;
}

int parseStock(dynamic value, {int fallback = 0}) {
  final parsed = parseDouble(value, fallback: fallback.toDouble());
  if (parsed.isNaN || parsed.isInfinite) return fallback;
  return parsed.floor();
}

String normalizeYesNo(dynamic value, {String fallback = 'N'}) {
  final text = (value ?? fallback).toString().trim().toUpperCase();
  if (text == 'Y' || text == 'YES' || text == '1' || text == 'TRUE') return 'Y';
  if (text == 'N' || text == 'NO' || text == '0' || text == 'FALSE' || text.isEmpty) return 'N';
  return fallback;
}

bool isLocalMediaHost(String host) {
  final value = host.toLowerCase();
  return value == 'localhost' ||
      value == '127.0.0.1' ||
      value.startsWith('192.168.') ||
      value.startsWith('10.') ||
      RegExp(r'^172\.(1[6-9]|2[0-9]|3[0-1])\.').hasMatch(value);
}

String localizeMediaUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return value;
  final host = uri.host.toLowerCase();
  final path = uri.path.replaceAll(RegExp(r'/{2,}'), '/');
  final rewriteHost = host == 'api.shoppurs.in' || host == 'shoppursshop.onrender.com';
  if (rewriteHost) {
    if (path.startsWith('/uploads/')) return '${ApiConfig.baseUrl}$path';
    if (path.startsWith('/assets/')) {
      return '${ApiConfig.baseUrl}/uploads/${path.substring('/assets/'.length)}';
    }
  }
  if (value.startsWith('http://') && !isLocalMediaHost(host)) {
    return 'https://${value.substring(7)}';
  }
  return value.replaceAllMapped(RegExp(r'(?<!:)/{2,}'), (_) => '/');
}

int parseUnitValue(dynamic value, {int fallback = 1}) {
  if (value == null) return fallback;
  if (value is int) return value == 0 ? fallback : value;
  if (value is num) return value.round() == 0 ? fallback : value.round();
  final cleaned = value.toString().replaceAll(RegExp(r'[^0-9.]'), '');
  final parsed = num.tryParse(cleaned);
  if (parsed == null || parsed == 0) return fallback;
  return parsed.round();
}

int? parseRouteId(dynamic args) {
  if (args == null) return null;
  if (args is int) return args;
  if (args is Product) return args.id;
  if (args is Map) {
    return parseInt(args['PROD_ID'] ?? args['ORDER_ID'] ?? args['id'] ?? args['productId']);
  }
  return parseInt(args);
}

/// Normalize Shop QR / phone payloads to a 10-digit mobile number.
String normalizePhoneFromQr(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.length >= 10) {
    return digits.substring(digits.length - 10);
  }
  return digits;
}

String mediaUrl(dynamic raw, {String folder = 'products'}) {
  if (raw == null) return '';
  var value = raw.toString().trim();
  if (value.isEmpty || value == 'null') return '';

  const productPrefix = '/uploads/products/';
  if (value.startsWith('${productPrefix}http')) {
    value = value.substring(productPrefix.length);
  }

  if (value.startsWith('http://') || value.startsWith('https://')) {
    return localizeMediaUrl(value);
  }
  if (value.startsWith('/')) {
    return '${ApiConfig.baseUrl}$value';
  }
  return '${ApiConfig.baseUrl}/uploads/$folder/$value';
}

String formatDateOnly(String? dateString) {
  if (dateString == null || dateString.isEmpty) return '';
  try {
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateString)) {
      return dateString;
    }
    final date = DateTime.parse(dateString).toLocal();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  } catch (_) {
    return dateString;
  }
}

DateTime parseDateTime(dynamic value, {DateTime? fallback}) {
  if (value == null) return fallback ?? DateTime.now();
  try {
    return DateTime.parse(value.toString()).toLocal();
  } catch (_) {
    return fallback ?? DateTime.now();
  }
}

dynamic unitField(Map unit, List<String> keys) {
  for (final key in keys) {
    if (unit.containsKey(key) && unit[key] != null) return unit[key];
  }
  return null;
}

int? unitIdOf(Map unit) => parseInt(unitField(unit, const ['PU_ID', 'id', 'unitId']));

String unitNameOf(Map unit) =>
    (unitField(unit, const ['PU_PROD_UNIT', 'name', 'unitName']) ?? '').toString();

String unitValueOf(Map unit) =>
    (unitField(unit, const ['PU_PROD_UNIT_VALUE', 'value', 'unitValue']) ?? '1').toString();

String unitRateOf(Map unit) =>
    (unitField(unit, const ['PU_PROD_RATE', 'rate', 'unitRate']) ?? '0').toString();

List<Map<String, dynamic>> normalizeUnits(List<dynamic>? units) {
  if (units == null) return [];
  return units.map((unit) {
    final map = unit is Map<String, dynamic>
        ? Map<String, dynamic>.from(unit)
        : Map<String, dynamic>.from(unit as Map);
    map['PU_ID'] = unitIdOf(map);
    map['id'] = map['PU_ID'];
    map['PU_PROD_UNIT'] = unitNameOf(map);
    map['name'] = map['PU_PROD_UNIT'];
    map['PU_PROD_UNIT_VALUE'] = unitValueOf(map);
    map['value'] = map['PU_PROD_UNIT_VALUE'];
    map['PU_PROD_RATE'] = unitRateOf(map);
    map['rate'] = map['PU_PROD_RATE'];
    return map;
  }).toList();
}
