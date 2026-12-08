import '../utils/app_utils.dart';

class SubCategory {
  final int id;
  final String name;
  final int categoryId;
  final String image;
  final bool isShow;
  final String delStatus;
  final String createdBy;
  final String updatedBy;
  final DateTime createdDate;
  final DateTime updatedDate;

  SubCategory({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.image,
    this.isShow = true,
    required this.delStatus,
    required this.createdBy,
    required this.updatedBy,
    required this.createdDate,
    required this.updatedDate,
  });

  factory SubCategory.fromJson(Map<String, dynamic> json) {
    final rawShow = json['is_show'] ?? json['IS_SHOW'] ?? 1;
    return SubCategory(
      id: parseInt(json['SUB_CATEGORY_ID']) ?? 0,
      name: json['SUB_CATEGORY_NAME']?.toString() ?? '',
      categoryId: parseInt(json['SUB_CATEGORY_CAT_ID']) ?? 0,
      image: mediaUrl(json['SUB_CAT_IMAGE'], folder: 'subcategory'),
      isShow: rawShow == true || rawShow == 1 || rawShow?.toString() == '1',
      delStatus: json['DEL_STATUS']?.toString() ?? '0',
      createdBy: json['CREATED_BY']?.toString() ?? '',
      updatedBy: json['UPDATED_BY']?.toString() ?? '',
      createdDate: parseDateTime(json['CREATED_DATE']),
      updatedDate: parseDateTime(json['UPDATED_DATE']),
    );
  }

  String get imageUrl => image;
} 