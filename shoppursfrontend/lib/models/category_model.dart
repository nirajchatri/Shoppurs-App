import '../utils/app_utils.dart';

class Category {
  final int id;
  final String name;
  final String imageUrl;
  final bool isShow;
  final List<Map<String, dynamic>>? subCategories;

  Category({
    required this.id,
    required this.name,
    required this.imageUrl,
    this.isShow = true,
    this.subCategories,
  });

  factory Category.fromJson(Map<String, dynamic> json) {
    final rawShow = json['is_show'] ?? json['IS_SHOW'] ?? 1;
    return Category(
      id: parseInt(json['CATEGORY_ID']) ?? 0,
      name: json['CATEGORY_NAME']?.toString() ?? '',
      imageUrl: mediaUrl(json['CAT_IMAGE'], folder: 'category'),
      isShow: rawShow == true || rawShow == 1 || rawShow?.toString() == '1',
      subCategories: json['sub_categories'] != null 
        ? List<Map<String, dynamic>>.from(json['sub_categories'])
        : null,
    );
  }
} 