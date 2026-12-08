import '../utils/app_utils.dart';

class Product {
  final int id;
  final String name;
  final String desc;
  final String mrp;
  final String sp;
  final String image1;
  final List<dynamic> units;
  final int? prodSubCatId;
  final String? prodCode;
  final String? prodReorderLevel;
  final String? prodQoh;
  final String? prodHsnCode;
  final String? prodCgst;
  final String? prodIgst;
  final String? prodSgst;
  final String? prodMfgDate;
  final String? prodExpiryDate;
  final String? prodMfgBy;
  final String? prodImage2;
  final String? prodImage3;
  final int? prodCatId;
  final int? prodBrandId;
  final String? brandName;
  final String? brandImage;
  final String? isBarcodeAvailable;
  final String? barcodes;

  Product({
    required this.id,
    required this.name,
    required this.desc,
    required this.mrp,
    required this.sp,
    required this.image1,
    required this.units,
    this.prodSubCatId,
    this.prodCode,
    this.prodReorderLevel,
    this.prodQoh,
    this.prodHsnCode,
    this.prodCgst,
    this.prodIgst,
    this.prodSgst,
    this.prodMfgDate,
    this.prodExpiryDate,
    this.prodMfgBy,
    this.prodImage2,
    this.prodImage3,
    this.prodCatId,
    this.prodBrandId,
    this.brandName,
    this.brandImage,
    this.isBarcodeAvailable,
    this.barcodes,
  });

  factory Product.fromJson(Map<String, dynamic> json) {
    return Product(
      id: parseInt(json['PROD_ID']) ?? 0,
      name: json['PROD_NAME']?.toString() ?? '',
      desc: json['PROD_DESC']?.toString() ?? '',
      mrp: json['PROD_MRP']?.toString() ?? '',
      sp: json['PROD_SP']?.toString() ?? '',
      image1: mediaUrl(json['PROD_IMAGE_1']),
      units: normalizeUnits(json['units'] is List ? json['units'] as List : const []),
      prodSubCatId: parseInt(json['PROD_SUB_CAT_ID']),
      prodCode: json['PROD_CODE']?.toString(),
      prodReorderLevel: json['PROD_REORDER_LEVEL']?.toString(),
      prodQoh: json['PROD_QOH']?.toString(),
      prodHsnCode: json['PROD_HSN_CODE']?.toString(),
      prodCgst: json['PROD_CGST']?.toString(),
      prodIgst: json['PROD_IGST']?.toString(),
      prodSgst: json['PROD_SGST']?.toString(),
      prodMfgDate: json['PROD_MFG_DATE']?.toString(),
      prodExpiryDate: json['PROD_EXPIRY_DATE']?.toString(),
      prodMfgBy: json['PROD_MFG_BY']?.toString(),
      prodImage2: mediaUrl(json['PROD_IMAGE_2']),
      prodImage3: mediaUrl(json['PROD_IMAGE_3']),
      prodCatId: parseInt(json['PROD_CAT_ID']),
      prodBrandId: parseInt(json['PROD_BRAND_ID']),
      brandName: json['BRAND_NAME']?.toString(),
      brandImage: mediaUrl(json['BRAND_IMAGE'], folder: 'brands'),
      isBarcodeAvailable: json['IS_BARCODE_AVAILABLE']?.toString(),
      barcodes: json['barcodes']?.toString(),
    );
  }

  Product copyWith({
    int? prodBrandId,
    String? brandName,
    String? brandImage,
    bool clearBrand = false,
  }) {
    return Product(
      id: id,
      name: name,
      desc: desc,
      mrp: mrp,
      sp: sp,
      image1: image1,
      units: units,
      prodSubCatId: prodSubCatId,
      prodCode: prodCode,
      prodReorderLevel: prodReorderLevel,
      prodQoh: prodQoh,
      prodHsnCode: prodHsnCode,
      prodCgst: prodCgst,
      prodIgst: prodIgst,
      prodSgst: prodSgst,
      prodMfgDate: prodMfgDate,
      prodExpiryDate: prodExpiryDate,
      prodMfgBy: prodMfgBy,
      prodImage2: prodImage2,
      prodImage3: prodImage3,
      prodCatId: prodCatId,
      prodBrandId: clearBrand ? null : (prodBrandId ?? this.prodBrandId),
      brandName: clearBrand ? null : (brandName ?? this.brandName),
      brandImage: clearBrand ? null : (brandImage ?? this.brandImage),
      isBarcodeAvailable: isBarcodeAvailable,
      barcodes: barcodes,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'PROD_ID': id,
      'PROD_NAME': name,
      'PROD_DESC': desc,
      'PROD_MRP': mrp,
      'PROD_SP': sp,
      'PROD_IMAGE_1': image1,
      'units': units,
      'PROD_SUB_CAT_ID': prodSubCatId,
      'PROD_CODE': prodCode,
      'PROD_REORDER_LEVEL': prodReorderLevel,
      'PROD_QOH': prodQoh,
      'PROD_HSN_CODE': prodHsnCode,
      'PROD_CGST': prodCgst,
      'PROD_IGST': prodIgst,
      'PROD_SGST': prodSgst,
      'PROD_MFG_DATE': prodMfgDate,
      'PROD_EXPIRY_DATE': prodExpiryDate,
      'PROD_MFG_BY': prodMfgBy,
      'PROD_IMAGE_2': prodImage2,
      'PROD_IMAGE_3': prodImage3,
      'PROD_CAT_ID': prodCatId,
      'PROD_BRAND_ID': prodBrandId,
      'BRAND_NAME': brandName,
      'BRAND_IMAGE': brandImage,
      'IS_BARCODE_AVAILABLE': isBarcodeAvailable,
      'barcodes': barcodes,
    };
  }
} 