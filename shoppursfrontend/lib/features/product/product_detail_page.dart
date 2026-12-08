import 'package:flutter/material.dart';
import '../../models/product_model.dart';
import '../../models/user_model.dart';
import '../../services/product_service.dart';
import '../../services/cart_service.dart';
import '../../services/auth_service.dart';
import '../../services/brand_service.dart';
import '../../services/wishlist_service.dart';
import '../../utils/app_utils.dart';
import 'brand_products_page.dart';
import 'dart:async';

class ProductDetailPage extends StatefulWidget {
  const ProductDetailPage({Key? key}) : super(key: key);

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  final ProductService _productService = ProductService();
  final CartService _cartService = CartService();
  final AuthService _authService = AuthService();
  final BrandService _brandService = BrandService();
  final WishlistService _wishlistService = WishlistService();
  Product? _product;
  bool _isWishlisted = false;
  User? _user;
  bool _isLoading = true;
  bool _isSavingBrand = false;
  List<Map<String, dynamic>> _brands = [];
  String? _error;
  int _quantity = 1;
  int? _selectedUnitId;
  bool _isAdding = false;
  Map<String, dynamic>? _selectedUnit;
  bool _isInitialized = false;
  int _cartCount = 0;
  Timer? _cartCountTimer;
  int _selectedImageIndex = 0; // Track which image is currently displayed

  @override
  void initState() {
    super.initState();
    debugPrint('Initial state - selectedUnitId: $_selectedUnitId, selectedUnit: $_selectedUnit');
  }

  @override
  void dispose() {
    _cartCountTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isInitialized) {
      final productId = parseRouteId(ModalRoute.of(context)!.settings.arguments);
      if (productId == null) {
        setState(() {
          _error = 'Product ID not found.';
          _isLoading = false;
        });
      } else {
        _fetchProductAndUser(productId);
      }
      _isInitialized = true;
    }
  }

  Future<void> _fetchProductAndUser(int productId) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    
    try {
      final productResult = await _productService.getProductDetails(productId, context: context);
      final user = await _authService.getUser();
      
      if (productResult['success'] != true) {
        throw Exception(productResult['message'] ?? 'Failed to load product');
      }
      
      final product = productResult['data'] as Product;
      
      if (!mounted) return;

      setState(() {
        _product = product;
        _user = user;
        _selectedImageIndex = 0; // Reset to first image when loading new product
        if (product.units.isNotEmpty) {
          final firstUnit = product.units[0];
          _selectedUnitId = unitIdOf(firstUnit);
          _selectedUnit = firstUnit;
          _quantity = parseUnitValue(unitValueOf(firstUnit));
          
          debugPrint('Initial unit setup - ID: $_selectedUnitId, Unit: $_selectedUnit');
        }
        _isLoading = false;
      });
      final saved = await _wishlistService.isSaved(product.id);
      if (mounted) {
        setState(() {
          _isWishlisted = saved;
        });
      }

      if (user?.role.toLowerCase() == 'admin') {
        await _loadBrands();
      }

      // Start fetching cart count after user is loaded and if they are a customer or employee
      if (user?.role.toLowerCase() == 'customer' || user?.role.toLowerCase() == 'employee') {
        await _fetchCartCount();
        // Setup periodic cart count refresh
        _cartCountTimer?.cancel(); // Cancel any existing timer
        _cartCountTimer = Timer.periodic(const Duration(seconds: 30), (_) => _fetchCartCount());
      }
    } catch (e) {
      debugPrint('Error fetching product: $e');
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  void _updateSelectedUnit(int? unitId) {
    debugPrint('Updating unit: $unitId');
    if (_product == null || unitId == null) return;
    
    try {
      final newUnit = _product!.units.firstWhere(
        (unit) => unitIdOf(unit) == unitId,
      );

      debugPrint('Found new unit: $newUnit');

      if (!mounted) return;
      
      setState(() {
        _selectedUnitId = unitId;
        _selectedUnit = Map<String, dynamic>.from(newUnit); // Create a new map to ensure state update
        _quantity = parseUnitValue(unitValueOf(newUnit));
      });
    } catch (e) {
      debugPrint('Error updating unit: $e');
    }
  }

  void _incrementQuantity() {
    if (_selectedUnit == null) return;
    final unitValue = parseUnitValue(unitValueOf(_selectedUnit!));
    final availableQoh = parseStock(_product?.prodQoh);
    
    setState(() {
      // Only increment if the new quantity doesn't exceed available stock
      if (_quantity + unitValue <= availableQoh) {
        _quantity += unitValue;
      } else {
        // Show message when trying to add more than available
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Only $availableQoh units available in stock'),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    });
  }

  void _decrementQuantity() {
    if (_selectedUnit == null) return;
    final unitValue = parseUnitValue(unitValueOf(_selectedUnit!));
    if (_quantity > unitValue) {
      setState(() {
        _quantity -= unitValue;
      });
    }
  }

  double _calculateTotalPrice() {
    if (_selectedUnit == null) return 0.0;
    final unitRate = parseDouble(unitRateOf(_selectedUnit!));
    final unitValue = parseUnitValue(unitValueOf(_selectedUnit!));
    return (_quantity / unitValue) * unitRate;
  }

  Color _getStockStatusColor() {
    final availableQoh = parseStock(_product?.prodQoh);
    if (availableQoh <= 0) {
      return Colors.red;
    } else if (availableQoh <= 5) {
      return Colors.orange;
    } else {
      return Colors.green;
    }
  }

  IconData _getStockStatusIcon() {
    final availableQoh = parseStock(_product?.prodQoh);
    if (availableQoh <= 0) {
      return Icons.error;
    } else if (availableQoh <= 5) {
      return Icons.warning;
    } else {
      return Icons.check_circle;
    }
  }

  String _getStockStatusText() {
    final availableQoh = parseStock(_product?.prodQoh);
    if (availableQoh <= 0) {
      return 'OUT OF STOCK';
    } else if (availableQoh <= 5) {
      return 'LOW STOCK';
    } else {
      return 'IN STOCK';
    }
  }

  Future<void> _fetchCartCount() async {
    if (_user?.role.toLowerCase() != 'customer' && _user?.role.toLowerCase() != 'employee') return;
    
    try {
      final cartData = await _cartService.getCartCount();
      if (mounted) {
        setState(() {
          // Badge = total product quantity in cart (hide when empty)
          final qty = parseCount(cartData['totalQuantity']);
          _cartCount = qty > 0 ? qty : 0;
        });
      }
    } catch (e) {
      debugPrint('Error fetching cart count: $e');
      if (mounted) {
        setState(() {
          _cartCount = 0;
        });
      }
    }
  }

  Future<void> _addToCart() async {
    if (_product == null || _selectedUnitId == null) return;
    
    // Check if requested quantity is available
    final availableQoh = parseStock(_product!.prodQoh);
    if (_quantity > availableQoh) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Only $availableQoh units available in stock'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    
    setState(() {
      _isAdding = true;
    });
    try {
      final result = await _cartService.addToCart(
        productId: _product!.id,
        quantity: _quantity,
        unitId: _selectedUnitId!,
      );
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['message'] ?? 'Added to cart'),
            backgroundColor: result['success'] == true ? Colors.green : Colors.red,
          ),
        );
        // Refresh cart count immediately after adding item
        await _fetchCartCount();
      }
    } catch (e) {
      debugPrint('Error adding to cart: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to add to cart: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAdding = false;
        });
      }
    }
  }

  Future<void> _editProduct() async {
    if (_product == null) return;
    
    final result = await Navigator.pushNamed(
      context,
      '/edit-product',
      arguments: _product,
    );
    
    // If the edit was successful, refresh the product data
    if (result == true) {
      if (!mounted) return;
      final productId = parseRouteId(ModalRoute.of(context)!.settings.arguments);
      if (productId != null) {
        _fetchProductAndUser(productId);
      }
    }
  }

  Future<void> _loadBrands() async {
    final result = await _brandService.getBrands(context: context, includeHidden: true);
    if (!mounted) return;
    if (result['success'] == true) {
      setState(() {
        _brands = List<Map<String, dynamic>>.from(result['data'] ?? []);
      });
    }
  }

  Future<void> _linkBrand(int? brandId) async {
    if (_product == null || _isSavingBrand) return;

    setState(() => _isSavingBrand = true);
    try {
      final result = await _productService.updateProductBrand(
        _product!.id,
        brandId,
        context: context,
      );
      if (!mounted) return;

      if (result['success'] == true) {
        Map<String, dynamic>? brand;
        if (brandId != null) {
          for (final item in _brands) {
            if (parseInt(item['id']) == brandId) {
              brand = item;
              break;
            }
          }
        }
        setState(() {
          _product = brandId == null
              ? _product!.copyWith(clearBrand: true)
              : _product!.copyWith(
                  prodBrandId: brandId,
                  brandName: brand?['brand_name']?.toString(),
                  brandImage: mediaUrl(brand?['image_url'], folder: 'brands'),
                );
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['message'] ?? 'Brand updated'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['message'] ?? 'Failed to update brand'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingBrand = false);
      }
    }
  }

  void _openBrandProducts() {
    final brandId = _product?.prodBrandId;
    if (brandId == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BrandProductsPage(
          brandId: brandId,
          brandName: _product?.brandName,
          brandImage: _product?.brandImage,
        ),
      ),
    );
  }

  Widget _buildBrandSection() {
    if (_product == null) return const SizedBox.shrink();

    final isAdmin = _user?.role.toLowerCase() == 'admin';
    final brandName = _product!.brandName?.trim();
    final hasBrand = brandName != null && brandName.isNotEmpty;

    if (!isAdmin && !hasBrand) {
      return const SizedBox.shrink();
    }

    final selectedBrandId = _brands.any((brand) => parseInt(brand['id']) == _product!.prodBrandId)
        ? _product!.prodBrandId
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasBrand)
          InkWell(
            onTap: _openBrandProducts,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  if ((_product!.brandImage ?? '').isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(
                        mediaUrl(_product!.brandImage, folder: 'brands'),
                        width: 28,
                        height: 28,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.storefront,
                          size: 22,
                          color: Color(0xFF9B1B1B),
                        ),
                      ),
                    )
                  else
                    const Icon(Icons.storefront, size: 22, color: Color(0xFF9B1B1B)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Brand: $brandName',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF9B1B1B),
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.grey),
                ],
              ),
            ),
          ),
        if (isAdmin) ...[
          if (hasBrand) const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int?>(
                  value: selectedBrandId,
                  decoration: InputDecoration(
                    labelText: 'Link Brand',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('No Brand'),
                    ),
                    ..._brands.map((brand) {
                      final id = parseInt(brand['id']);
                      return DropdownMenuItem<int?>(
                        value: id,
                        child: Text(brand['brand_name']?.toString() ?? 'Brand'),
                      );
                    }),
                  ],
                  onChanged: _isSavingBrand
                      ? null
                      : (value) {
                          _linkBrand(value);
                        },
                ),
              ),
              if (_isSavingBrand) ...[
                const SizedBox(width: 12),
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildActionButton() {
    if (_user == null) {
      return const SizedBox.shrink(); // No button if user data is not loaded
    }

    // Check if product is out of stock
    final availableQoh = parseStock(_product?.prodQoh);

    switch (_user!.role.toLowerCase()) {
      case 'admin':
        return SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF9B1B1B),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _editProduct,
            child: const Text(
              'Edit Product',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        );
      case 'customer':
      case 'employee':
        return SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: availableQoh > 0 ? const Color(0xFF9B1B1B) : Colors.grey,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: (_isAdding || availableQoh <= 0) ? null : _addToCart,
            child: _isAdding
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    availableQoh > 0 ? 'Add to Bag' : 'Out of Stock',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
          ),
        );
      case 'deliver':
        return const SizedBox.shrink(); // No button for delivery users
      default:
        return const SizedBox.shrink(); // No button for unknown roles
    }
  }

  Widget _buildUnitDropdown() {
    if (_product == null || _product!.units.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Select Unit:', style: TextStyle(fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButtonHideUnderline(
            child: ButtonTheme(
              alignedDropdown: true,
              child: DropdownButton<int>(
                value: _product!.units.any((unit) => unitIdOf(unit) == _selectedUnitId) ? _selectedUnitId : null,
                isExpanded: true,
                icon: const Icon(Icons.arrow_drop_down),
                items: _product!.units
                    .where((unit) => unitIdOf(unit) != null)
                    .map<DropdownMenuItem<int>>((unit) {
                  final unitId = unitIdOf(unit)!;
                  return DropdownMenuItem<int>(
                    value: unitId,
                    child: Text(
                      '${unitValueOf(unit)} ${unitNameOf(unit)} - Rs. ${unitRateOf(unit)} each',
                      style: const TextStyle(fontSize: 16),
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  debugPrint('Dropdown value changed to: $value');
                  if (value != null && value != _selectedUnitId) {
                    _updateSelectedUnit(value);
                  }
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<String> _getProductImages() {
    if (_product == null) return [];
    
    List<String> images = [];
    
    // Add main image if exists
    if (_product!.image1.isNotEmpty) {
      images.add(_product!.image1);
    }
    
    // Add second image if exists
    if (_product!.prodImage2 != null && _product!.prodImage2!.isNotEmpty) {
      images.add(_product!.prodImage2!);
    }
    
    // Add third image if exists
    if (_product!.prodImage3 != null && _product!.prodImage3!.isNotEmpty) {
      images.add(_product!.prodImage3!);
    }
    
    return images;
  }

  Widget _buildImageGallery() {
    final images = _getProductImages();
    
    if (images.isEmpty) {
      return Center(
        child: Container(
          width: 180,
          height: 180,
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(Icons.image_not_supported, size: 64, color: Colors.grey),
        ),
      );
    }

    return Column(
      children: [
        // Main Image
        Container(
          width: double.infinity,
          height: 250,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.hardEdge,
          child: Image.network(
            mediaUrl(images[_selectedImageIndex]),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.image_not_supported, size: 64, color: Colors.grey),
          ),
        ),
        
        // Thumbnail Images (only show if there are multiple images)
        if (images.length > 1) ...[
          const SizedBox(height: 16),
          Container(
            height: 80,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: images.length,
                    itemBuilder: (context, index) {
                      final isSelected = index == _selectedImageIndex;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedImageIndex = index;
                          });
                        },
                        child: Container(
                          width: 70,
                          height: 70,
                          margin: const EdgeInsets.only(right: 12),
                          decoration: BoxDecoration(
                            color: Colors.grey[200],
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? const Color(0xFF9B1B1B) : Colors.grey.shade300,
                              width: isSelected ? 2 : 1,
                            ),
                          ),
                          clipBehavior: Clip.hardEdge,
                          child: Image.network(
                            mediaUrl(images[index]),
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(Icons.image_not_supported, size: 24, color: Colors.grey),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F6F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F6F9),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Product Detail',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: false,
        actions: [
          if (_product != null)
            IconButton(
              tooltip: _isWishlisted ? 'Remove from wishlist' : 'Add to wishlist',
              icon: Icon(
                _isWishlisted ? Icons.favorite : Icons.favorite_border,
                color: const Color(0xFF9B1B1B),
              ),
              onPressed: () async {
                final saved = await _wishlistService.toggle(_product!);
                if (!context.mounted) return;
                setState(() {
                  _isWishlisted = saved;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(saved ? 'Added to wishlist' : 'Removed from wishlist'),
                  ),
                );
              },
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
              : _product == null
                  ? const Center(child: Text('Product not found'))
                  : SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            _buildImageGallery(),
                            const SizedBox(height: 16),
                            Text(
                              _product!.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (_selectedUnit != null) ...[
                              Row(
                                children: [
                                  Text(
                                    'MRP: ',
                                    style: TextStyle(
                                      color: Colors.grey[600],
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    'Rs. ${_product!.mrp}',
                                    style: TextStyle(
                                      color: Colors.grey[600],
                                      fontSize: 14,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'SP: ',
                                    style: TextStyle(
                                      color: Color(0xFF9B1B1B),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  Text(
                                    'Rs. ${_product!.sp}',
                                    style: const TextStyle(
                                      color: Color(0xFF9B1B1B),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Rs. ${unitRateOf(_selectedUnit!)} per ${unitValueOf(_selectedUnit!)} ${unitNameOf(_selectedUnit!)}',
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Total: Rs. ${_calculateTotalPrice().toStringAsFixed(2)}',
                                style: const TextStyle(
                                  color: Colors.green,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            // Quantity on Hand Display
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _getStockStatusColor().withValues(alpha: 0.1),
                                border: Border.all(color: _getStockStatusColor(), width: 1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _getStockStatusIcon(),
                                    color: _getStockStatusColor(),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Stock: ${_product!.prodQoh ?? '0'} units available',
                                    style: TextStyle(
                                      color: _getStockStatusColor(),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    _getStockStatusText(),
                                    style: TextStyle(
                                      color: _getStockStatusColor(),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildBrandSection(),
                            const SizedBox(height: 8),
                            Text(
                              _product!.desc,
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (_product!.units.isNotEmpty) ...[
                              _buildUnitDropdown(),
                              const SizedBox(height: 16),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Text('Quantity:', style: TextStyle(fontWeight: FontWeight.w500)),
                                      const SizedBox(width: 8),
                                      Text(
                                        '(Max: ${_product!.prodQoh ?? '0'})',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.remove_circle_outline),
                                        onPressed: _selectedUnit != null ? _decrementQuantity : null,
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                        decoration: BoxDecoration(
                                          border: Border.all(color: Colors.grey.shade300),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          '$_quantity',
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.add_circle_outline),
                                        onPressed: (_selectedUnit != null && 
                                                   _quantity < (parseStock(_product!.prodQoh))) 
                                                 ? _incrementQuantity 
                                                 : null,
                                      ),
                                      if (_selectedUnit != null) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          _selectedUnit!['PU_PROD_UNIT'],
                                          style: const TextStyle(
                                            fontSize: 16,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 24),
                            _buildActionButton(),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
      floatingActionButton: (_user?.role.toLowerCase() == 'customer' || _user?.role.toLowerCase() == 'employee') &&
              _cartCount > 0
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                FloatingActionButton(
                  backgroundColor: const Color(0xFF9B1B1B),
                  onPressed: () {
                    Navigator.pushNamed(context, '/cart').then((_) {
                      // Refresh cart count when returning from cart page
                      _fetchCartCount();
                    });
                  },
                  child: const Icon(Icons.shopping_cart_outlined, color: Colors.white),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 20,
                      minHeight: 20,
                    ),
                    child: Text(
                      _cartCount.toString(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            )
          : null,
    );
  }
} 
