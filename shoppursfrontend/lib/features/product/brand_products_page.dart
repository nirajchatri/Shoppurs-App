import 'package:flutter/material.dart';

import '../../models/product_model.dart';
import '../../services/product_service.dart';
import '../../utils/app_utils.dart';

class BrandProductsPage extends StatefulWidget {
  final int brandId;
  final String? brandName;
  final String? brandImage;

  const BrandProductsPage({
    Key? key,
    required this.brandId,
    this.brandName,
    this.brandImage,
  }) : super(key: key);

  @override
  State<BrandProductsPage> createState() => _BrandProductsPageState();
}

class _BrandProductsPageState extends State<BrandProductsPage> {
  final ProductService _productService = ProductService();
  bool _isLoading = true;
  String? _error;
  String _brandName = '';
  String? _brandImage;
  List<Product> _products = [];

  @override
  void initState() {
    super.initState();
    _brandName = widget.brandName?.trim().isNotEmpty == true
        ? widget.brandName!.trim()
        : 'Brand Products';
    _brandImage = widget.brandImage;
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _productService.getProductsByBrand(
      widget.brandId,
      context: context,
    );

    if (!mounted) return;

    if (result['success'] == true) {
      final data = Map<String, dynamic>.from(result['data'] as Map);
      final brand = data['brand'] is Map
          ? Map<String, dynamic>.from(data['brand'] as Map)
          : <String, dynamic>{};
      setState(() {
        _products = List<Product>.from(data['products'] as List? ?? const []);
        _brandName = brand['brand_name']?.toString() ?? _brandName;
        _brandImage = brand['image_url']?.toString() ?? _brandImage;
        _isLoading = false;
      });
    } else {
      setState(() {
        _error = result['message']?.toString() ?? 'Failed to load products';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: Text(
          _brandName,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF9B1B1B),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF9B1B1B)),
              ),
            )
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _loadProducts,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      color: Colors.white,
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: (_brandImage ?? '').isNotEmpty
                                ? Image.network(
                                    mediaUrl(_brandImage, folder: 'brands'),
                                    width: 56,
                                    height: 56,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Icon(
                                      Icons.storefront,
                                      size: 40,
                                      color: Color(0xFF9B1B1B),
                                    ),
                                  )
                                : const Icon(
                                    Icons.storefront,
                                    size: 40,
                                    color: Color(0xFF9B1B1B),
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _brandName,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${_products.length} product${_products.length == 1 ? '' : 's'}',
                                  style: TextStyle(color: Colors.grey.shade600),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _products.isEmpty
                          ? const Center(
                              child: Text('No products linked to this brand yet'),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: _products.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final product = _products[index];
                                return Material(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () {
                                      Navigator.pushNamed(
                                        context,
                                        '/product-detail',
                                        arguments: product.id,
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(8),
                                            child: product.image1.isNotEmpty
                                                ? Image.network(
                                                    product.image1,
                                                    width: 64,
                                                    height: 64,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) =>
                                                        Container(
                                                      width: 64,
                                                      height: 64,
                                                      color: Colors.grey.shade200,
                                                      child: const Icon(Icons.image),
                                                    ),
                                                  )
                                                : Container(
                                                    width: 64,
                                                    height: 64,
                                                    color: Colors.grey.shade200,
                                                    child: const Icon(Icons.image),
                                                  ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  product.name,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 15,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  'Rs. ${product.sp}',
                                                  style: const TextStyle(
                                                    color: Color(0xFF9B1B1B),
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(Icons.chevron_right, color: Colors.grey),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
    );
  }
}
