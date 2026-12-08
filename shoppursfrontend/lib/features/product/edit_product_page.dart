import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'dart:io';
import '../../models/product_model.dart';
import '../../models/category_model.dart';
import '../../models/product_unit.dart';
import '../../services/product_service.dart';
import '../../services/category_service.dart';
import '../../services/brand_service.dart';
import 'dart:convert';
import '../../utils/app_utils.dart';

class EditProductPage extends StatefulWidget {
  const EditProductPage({Key? key}) : super(key: key);

  @override
  State<EditProductPage> createState() => _EditProductPageState();
}

class _EditProductPageState extends State<EditProductPage> {
  final _formKey = GlobalKey<FormState>();
  final ProductService _productService = ProductService();
  final CategoryService _categoryService = CategoryService();
  final BrandService _brandService = BrandService();

  // Controllers for form fields
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _descController = TextEditingController();
  final _mrpController = TextEditingController();
  final _spController = TextEditingController();
  final _reorderLevelController = TextEditingController();
  final _qohController = TextEditingController();
  final _hsnCodeController = TextEditingController();
  final _cgstController = TextEditingController();
  final _igstController = TextEditingController();
  final _sgstController = TextEditingController();
  final _mfgDateController = TextEditingController();
  final _expiryDateController = TextEditingController();
  final _mfgByController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  // Image files instead of URL controllers
  File? _prodImage1;
  File? _prodImage2;
  File? _prodImage3;
  String? _existingImage1;
  String? _existingImage2;
  String? _existingImage3;

  // Add controllers for the unit form
  final _unitNameController = TextEditingController();
  final _unitValueController = TextEditingController();
  final _unitRateController = TextEditingController();

  Product? _product;
  List<Category> _categories = [];
  List<Map<String, dynamic>> _subCategories = [];
  List<Map<String, dynamic>> _brands = [];
  int? _selectedCategoryId;
  int? _selectedSubCategoryId;
  int? _selectedBrandId;
  String _isBarcodeAvailable = 'N';
  bool _isLoading = true;
  bool _isLoadingSubcategories = false;
  bool _isSubmitting = false;
  String? _error;

  // Add this list to store product units
  List<ProductUnit> _productUnits = [];

  // Barcodes
  List<String> _barcodes = [];
  final _barcodeController = TextEditingController();
  bool _isScanning = false;

  // Image removal tracking
  final List<int> _imagesToRemove = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_product == null) {
      final product = ModalRoute.of(context)!.settings.arguments as Product;
      _product = product;
      _initializeForm();
    }
  }

  void _initializeForm() async {
    debugPrint('Starting _initializeForm');
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      // Pre-populate form with product data first
      debugPrint('Pre-populating form data');
      _populateFormData();

      final latest = await _productService.getProductDetails(_product!.id, context: context);
      if (latest['success'] == true && latest['data'] is Product) {
        _product = latest['data'] as Product;
        _populateFormData();
      }

      // Load categories and brands
      debugPrint('Loading categories');
      if (!mounted) return;
      final categoriesResult = await _categoryService.getCategories(context: context);
      if (!mounted) return;
      final brandsResult = await _brandService.getBrands(context: context, includeHidden: true);
      if (!mounted) return;

      if (categoriesResult['success'] == true) {
        final categories = List<Category>.from(categoriesResult['data'] ?? []);
        debugPrint('Loaded ${categories.length} categories');
        
        if (mounted) {
          setState(() {
            _categories = categories;
            _selectedCategoryId = _product!.prodCatId;
            if (brandsResult['success'] == true) {
              _brands = List<Map<String, dynamic>>.from(brandsResult['data'] ?? []);
            }
            debugPrint('Categories set in state: ${_categories.length}');
          });

          // Load initial subcategories
          if (_selectedCategoryId != null) {
            await _loadSubCategories(_selectedCategoryId!);
          }
        }
      } else {
        throw Exception(categoriesResult['message'] ?? 'Failed to load categories');
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
          debugPrint('Form initialization complete');
        });
      }
    } catch (e) {
      debugPrint('Error in _initializeForm: $e');
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _populateFormData() {
    debugPrint('Populating form data with product: ${_product!.toJson()}');
    _nameController.text = _product!.name;
    _codeController.text = _product!.prodCode ?? '';
    _descController.text = _product!.desc;
    _mrpController.text = _product!.mrp;
    _spController.text = _product!.sp;
    _reorderLevelController.text = _product!.prodReorderLevel ?? '';
    _qohController.text = _product!.prodQoh ?? '';
    _hsnCodeController.text = _product!.prodHsnCode ?? '';
    _cgstController.text = _product!.prodCgst ?? '';
    _igstController.text = _product!.prodIgst ?? '';
    _sgstController.text = _product!.prodSgst ?? '';
    _mfgDateController.text = formatDateOnly(_product!.prodMfgDate);
    _expiryDateController.text = formatDateOnly(_product!.prodExpiryDate);
    _mfgByController.text = _product!.prodMfgBy ?? '';
    _selectedBrandId = _product!.prodBrandId;
    _existingImage1 = _product!.image1;
    _existingImage2 = _product!.prodImage2;
    _existingImage3 = _product!.prodImage3;
    _isBarcodeAvailable = normalizeYesNo(_product!.isBarcodeAvailable);
    
    // Initialize barcodes from product data
    try {
      if (_product!.barcodes != null && _product!.barcodes!.isNotEmpty) {
        // barcodes come as comma-separated string from the API
        _barcodes = _product!.barcodes!.split(',').where((b) => b.trim().isNotEmpty).toList();
      }
    } catch (e) {
      debugPrint('Error loading barcodes: $e');
      _barcodes = [];
    }
    
    // Initialize product units from the existing product
    try {
      if (_product!.units.isNotEmpty) {
        debugPrint('Loading existing product units: ${_product!.units}');
        _productUnits = _product!.units.map((unit) => ProductUnit(
          unitName: unitNameOf(unit),
          unitValue: unitValueOf(unit),
          unitRate: unitRateOf(unit),
        )).toList();
        debugPrint('Loaded product units: $_productUnits');
      }
    } catch (e) {
      debugPrint('Error loading product units: $e');
      _productUnits = [];
    }
  }

  int? _parseId(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  bool _hasCategoryId(int? id) {
    if (id == null) return false;
    return _categories.any((category) => _parseId(category.id) == id);
  }

  bool _hasSubCategoryId(int? id) {
    if (id == null) return false;
    return _subCategories.any((subCategory) => _parseId(subCategory['SUB_CATEGORY_ID']) == id);
  }

  int? get _categoryDropdownValue =>
      _hasCategoryId(_selectedCategoryId) ? _selectedCategoryId : null;

  int? get _subCategoryDropdownValue =>
      _hasSubCategoryId(_selectedSubCategoryId) ? _selectedSubCategoryId : null;

  Future<void> _loadSubCategories(int categoryId) async {
    debugPrint('_loadSubCategories called with categoryId: $categoryId');
    
    if (mounted) {
      setState(() {
        _isLoadingSubcategories = true;
        _subCategories = [];
        _selectedSubCategoryId = null;
        debugPrint('Cleared subcategories state');
      });
    }

    try {
      debugPrint('Fetching subcategories from API');
      final result = await _categoryService.getSubCategoriesByCategoryId(categoryId, context: context);
      debugPrint('Received subcategories response: $result');
      
      if (mounted) {
        setState(() {
          if (result['success'] == true) {
            final subCategoriesData = result['data'] as List<dynamic>? ?? [];
            debugPrint('Raw subcategories data: $subCategoriesData');
            
            // Handle both SubCategory objects and raw data
            _subCategories = subCategoriesData.map((subCat) {
              if (subCat is Map<String, dynamic>) {
                // Check if it's a SubCategory object with 'id' field or raw data with 'SUB_CATEGORY_ID'
                if (subCat.containsKey('id')) {
                  // SubCategory object format
                  return {
                    'SUB_CATEGORY_ID': subCat['id'],
                    'SUB_CATEGORY_NAME': subCat['name'],
                  };
                } else {
                  // Raw data format
                  return {
                    'SUB_CATEGORY_ID': subCat['SUB_CATEGORY_ID'],
                    'SUB_CATEGORY_NAME': subCat['SUB_CATEGORY_NAME'],
                  };
                }
              } else {
                // If it's a SubCategory object
                return {
                  'SUB_CATEGORY_ID': subCat.id,
                  'SUB_CATEGORY_NAME': subCat.name,
                };
              }
            }).toList();
            
            // Only restore the product subcategory when it exists in the loaded list.
            // Invalid IDs (for example PROD_SUB_CAT_ID == category ID) crash DropdownButton.
            if (_product?.prodCatId == categoryId) {
              final productSubCatId = _parseId(_product?.prodSubCatId);
              _selectedSubCategoryId = _hasSubCategoryId(productSubCatId) ? productSubCatId : null;
            }
            debugPrint('Updated subcategories in state: $_subCategories');
          } else {
            _subCategories = [];
            debugPrint('Error from API: ${result['message']}');
          }
          _isLoadingSubcategories = false;
        });
      }
    } catch (e) {
      debugPrint('Error in _loadSubCategories: $e');
      debugPrint('Error stack trace: ${StackTrace.current}');
      if (mounted) {
        setState(() {
          _isLoadingSubcategories = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load subcategories: ${e.toString()}'),
            backgroundColor: Colors.red,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: () {
                debugPrint('Retrying subcategories load');
                _loadSubCategories(categoryId);
              },
            ),
          ),
        );
      }
    }
  }

  void _addUnit() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Add Unit',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              _buildTextField(
                label: 'Unit Name (e.g., KG, G)',
                controller: _unitNameController,
                validator: (value) => value?.isEmpty == true ? 'Unit name is required' : null,
              ),
              const SizedBox(height: 16),
              _buildTextField(
                label: 'Unit Value',
                controller: _unitValueController,
                keyboardType: TextInputType.number,
                validator: (value) => value?.isEmpty == true ? 'Unit value is required' : null,
              ),
              const SizedBox(height: 16),
              _buildTextField(
                label: 'Unit Rate',
                controller: _unitRateController,
                keyboardType: TextInputType.number,
                validator: (value) => value?.isEmpty == true ? 'Unit rate is required' : null,
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        side: BorderSide(color: Colors.grey.shade300),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        _unitNameController.clear();
                        _unitValueController.clear();
                        _unitRateController.clear();
                        Navigator.pop(context);
                      },
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          color: Colors.grey,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF9B1B1B),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        if (_unitNameController.text.isNotEmpty &&
                            _unitValueController.text.isNotEmpty &&
                            _unitRateController.text.isNotEmpty) {
                          setState(() {
                            _productUnits.add(
                              ProductUnit(
                                unitName: _unitNameController.text,
                                unitValue: _unitValueController.text,
                                unitRate: _unitRateController.text,
                              ),
                            );
                          });
                          _unitNameController.clear();
                          _unitValueController.clear();
                          _unitRateController.clear();
                          Navigator.pop(context);
                        }
                      },
                      child: const Text(
                        'Add',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnitsList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Product Units',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Color(0xFF9B1B1B),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              color: const Color(0xFF9B1B1B),
              onPressed: _addUnit,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_productUnits.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: Text(
                'No units added yet. Click the + button to add units.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _productUnits.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final unit = _productUnits[index];
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            unit.unitName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Value: ${unit.unitValue}',
                            style: TextStyle(
                              color: Colors.grey.shade600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Rate: Rs. ${unit.unitRate}',
                            style: const TextStyle(
                              color: Color(0xFF9B1B1B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      color: Colors.red,
                      onPressed: () {
                        setState(() {
                          _productUnits.removeAt(index);
                        });
                      },
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_productUnits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one unit for the product'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      // Map product units to match API format
      final List<Map<String, String>> formattedUnits = _productUnits.map((unit) => {
        'unitName': unit.unitName,
        'unitValue': unit.unitValue,
        'unitRate': unit.unitRate,
      }).toList();

      debugPrint('Formatted units for API: $formattedUnits');

      final productData = {
        'prodSubCatId': _selectedSubCategoryId,
        'prodName': _nameController.text.trim(),
        'prodCode': _codeController.text.trim(),
        'prodDesc': _descController.text.trim(),
        'prodMrp': double.tryParse(_mrpController.text) ?? 0.0,
        'prodSp': double.tryParse(_spController.text) ?? 0.0,
        'prodReorderLevel': parseStock(_reorderLevelController.text),
        'prodQoh': parseStock(_qohController.text),
        'prodHsnCode': _hsnCodeController.text.trim(),
        'prodCgst': double.tryParse(_cgstController.text) ?? 0.0,
        'prodIgst': double.tryParse(_igstController.text) ?? 0.0,
        'prodSgst': double.tryParse(_sgstController.text) ?? 0.0,
        'prodMfgDate': _mfgDateController.text.isEmpty ? null : _mfgDateController.text,
        'prodExpiryDate': _expiryDateController.text.isEmpty ? null : _expiryDateController.text,
        'prodMfgBy': _mfgByController.text.trim(),
        'prodCatId': _selectedCategoryId,
        'prodBrandId': _selectedBrandId?.toString() ?? '',
        'isBarcodeAvailable': _isBarcodeAvailable,
        'productUnits': jsonEncode(formattedUnits),
        'barcodes': jsonEncode(_barcodes),
      };

      // Create files map for new images
      final Map<String, File> files = {};
      if (_prodImage1 != null) files['prodImage1'] = _prodImage1!;
      if (_prodImage2 != null) files['prodImage2'] = _prodImage2!;
      if (_prodImage3 != null) files['prodImage3'] = _prodImage3!;

      debugPrint('=== EDIT PRODUCT PAYLOAD DEBUG ===');
      debugPrint('Product ID: ${_product!.id}');
      debugPrint('Product Data:');
      productData.forEach((key, value) {
        debugPrint('  $key: $value (${value.runtimeType})');
      });
      debugPrint('');
      debugPrint('Formatted Units JSON: ${jsonEncode(formattedUnits)}');
      debugPrint('Barcodes JSON: ${jsonEncode(_barcodes)}');
      debugPrint('');
      debugPrint('Files to upload:');
      files.forEach((key, file) {
        debugPrint('  $key: ${file.path} (${file.lengthSync()} bytes)');
      });
      debugPrint('');
      debugPrint('Images to remove: $_imagesToRemove');
      debugPrint('Existing images:');
      debugPrint('  Image1: $_existingImage1');
      debugPrint('  Image2: $_existingImage2');
      debugPrint('  Image3: $_existingImage3');
      debugPrint('=== END PAYLOAD DEBUG ===');

      final result = await _productService.updateProductWithImages(
        _product!.id, 
        productData, 
        files,
        removeImages: _imagesToRemove,
      );
      debugPrint('API Response:');
      debugPrint('$result');
      
      if (mounted) {
        if (result['success'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result['message'] ?? 'Product updated successfully'),
              backgroundColor: Colors.green,
            ),
          );
          Navigator.pop(context, true);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result['message'] ?? 'Failed to update product'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e, stackTrace) {
      debugPrint('Error updating product: $e');
      debugPrint('Stack trace: $stackTrace');
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _descController.dispose();
    _mrpController.dispose();
    _spController.dispose();
    _reorderLevelController.dispose();
    _qohController.dispose();
    _hsnCodeController.dispose();
    _cgstController.dispose();
    _igstController.dispose();
    _sgstController.dispose();
    _mfgDateController.dispose();
    _expiryDateController.dispose();
    _mfgByController.dispose();
    _unitNameController.dispose();
    _unitValueController.dispose();
    _unitRateController.dispose();
    _barcodeController.dispose();
    super.dispose();
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    int maxLines = 1,
    Widget? suffixIcon,
    bool readOnly = false,
    VoidCallback? onTap,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 16,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            validator: validator,
            maxLines: maxLines,
            readOnly: readOnly,
            onTap: onTap,
            decoration: InputDecoration(
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              suffixIcon: suffixIcon,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDropdown<T>({
    required String label,
    required T? value,
    required List<DropdownMenuItem<T>> items,
    required void Function(T?) onChanged,
    String? Function(T?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 16,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: DropdownButtonFormField<T>(
            value: value,
            items: items,
            onChanged: onChanged,
            validator: validator,
            decoration: const InputDecoration(
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _selectDate(TextEditingController controller) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      final formattedDate = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      controller.text = formattedDate;
    }
  }

  Future<void> _pickImage(int imageNumber) async {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Select Image Source',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      Navigator.pop(context);
                      try {
                        final XFile? image = await _imagePicker.pickImage(
                          source: ImageSource.camera,
                          imageQuality: 85,
                          maxWidth: 1920,
                          maxHeight: 1080,
                        );
                        if (image != null) {
                          final extension = image.path.split('.').last.toLowerCase();
                          if (['jpg', 'jpeg', 'png', 'gif', 'webp'].contains(extension)) {
                            setState(() {
                              switch (imageNumber) {
                                case 1:
                                  _prodImage1 = File(image.path);
                                  break;
                                case 2:
                                  _prodImage2 = File(image.path);
                                  break;
                                case 3:
                                  _prodImage3 = File(image.path);
                                  break;
                              }
                            });
                          } else {
                            if (!mounted) return;
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text('Please select a valid image file (jpg, png, gif, webp)'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      } catch (e) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text('Error selecting image: $e'),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Column(
                        children: [
                          Icon(
                            Icons.camera_alt,
                            size: 40,
                            color: Color(0xFF9B1B1B),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Camera',
                            style: TextStyle(
                              color: Color(0xFF9B1B1B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      Navigator.pop(context);
                      try {
                        final XFile? image = await _imagePicker.pickImage(
                          source: ImageSource.gallery,
                          imageQuality: 85,
                          maxWidth: 1920,
                          maxHeight: 1080,
                          requestFullMetadata: false,
                        );
                        if (image != null) {
                          final extension = image.path.split('.').last.toLowerCase();
                          if (['jpg', 'jpeg', 'png', 'gif', 'webp'].contains(extension)) {
                            setState(() {
                              switch (imageNumber) {
                                case 1:
                                  _prodImage1 = File(image.path);
                                  break;
                                case 2:
                                  _prodImage2 = File(image.path);
                                  break;
                                case 3:
                                  _prodImage3 = File(image.path);
                                  break;
                              }
                            });
                          } else {
                            if (!mounted) return;
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text('Please select a valid image file (jpg, png, gif, webp)'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      } catch (e) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text('Error selecting image: $e'),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Column(
                        children: [
                          Icon(
                            Icons.photo_library,
                            size: 40,
                            color: Color(0xFF9B1B1B),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Gallery',
                            style: TextStyle(
                              color: Color(0xFF9B1B1B),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildImagePicker(String label, File? imageFile, String? existingImageUrl, int imageNumber, {bool required = false}) {
    final bool hasNewImage = imageFile != null;
    final bool hasExistingImage = existingImageUrl != null && existingImageUrl.isNotEmpty && !_imagesToRemove.contains(imageNumber);
    final bool hasAnyImage = hasNewImage || hasExistingImage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label + (required ? ' *' : ''),
          style: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 16,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 120,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: hasAnyImage
              ? Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: hasNewImage
                          ? Image.file(
                              imageFile,
                              width: double.infinity,
                              height: 120,
                              fit: BoxFit.cover,
                            )
                          : Image.network(
                              mediaUrl(existingImageUrl),
                              fit: BoxFit.cover,
                              width: double.infinity,
                              height: 120,
                              errorBuilder: (context, error, stackTrace) => Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(Icons.image, color: Colors.grey),
                              ),
                            ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (hasExistingImage && !hasNewImage)
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _imagesToRemove.add(imageNumber);
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.orange,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.delete,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                switch (imageNumber) {
                                  case 1:
                                    _prodImage1 = null;
                                    break;
                                  case 2:
                                    _prodImage2 = null;
                                    break;
                                  case 3:
                                    _prodImage3 = null;
                                    break;
                                }
                                if (!hasNewImage) {
                                  _imagesToRemove.remove(imageNumber);
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                color: Colors.red,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.close,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: GestureDetector(
                        onTap: () => _pickImage(imageNumber),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF9B1B1B),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Icon(
                            Icons.edit,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : GestureDetector(
                  onTap: () => _pickImage(imageNumber),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_photo_alternate,
                        size: 40,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Tap to add image',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  void _addBarcode() {
    if (_barcodeController.text.trim().isNotEmpty) {
      final barcode = _barcodeController.text.trim();
      if (!_barcodes.contains(barcode)) {
        setState(() {
          _barcodes.add(barcode);
          _barcodeController.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Barcode "$barcode" added successfully'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This barcode is already added'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _scanBarcode() async {
    setState(() {
      _isScanning = false;
    });
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: SizedBox(
          height: 400,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Color(0xFF9B1B1B),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Scan Barcode',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () {
                        setState(() {
                          _isScanning = false;
                        });
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
                  child: MobileScanner(
                    onDetect: (capture) {
                      if (_isScanning) return;
                      
                      final List<Barcode> barcodes = capture.barcodes;
                      for (final barcode in barcodes) {
                        if (barcode.rawValue != null && barcode.rawValue!.isNotEmpty) {
                          final scannedValue = barcode.rawValue!;
                          
                          setState(() {
                            _isScanning = true;
                          });
                          
                          Navigator.of(context).pop();
                          
                          if (!_barcodes.contains(scannedValue)) {
                            setState(() {
                              _barcodes.add(scannedValue);
                              _isScanning = false;
                            });
                            
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Barcode "$scannedValue" scanned and added successfully'),
                                  backgroundColor: Colors.green,
                                  duration: const Duration(seconds: 3),
                                ),
                              );
                            }
                          } else {
                            setState(() {
                              _isScanning = false;
                            });
                            
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('This barcode is already added'),
                                  backgroundColor: Colors.orange,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          }
                          break;
                        }
                      }
                    },
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                child: const Text(
                  'Point your camera at a barcode to scan',
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 14,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBarcodesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Barcodes',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Color(0xFF9B1B1B),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _buildTextField(
                label: 'Barcode',
                controller: _barcodeController,
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9B1B1B),
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _addBarcode,
              child: const Icon(
                Icons.add,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _scanBarcode,
              child: const Icon(
                Icons.qr_code_scanner,
                color: Colors.white,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_barcodes.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: Text(
                'No barcodes added yet. Use the scanner or add manually.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _barcodes.map((barcode) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF9B1B1B).withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.qr_code,
                    size: 16,
                    color: Color(0xFF9B1B1B),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    barcode,
                    style: const TextStyle(
                      color: Color(0xFF9B1B1B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _barcodes.remove(barcode);
                      });
                    },
                    child: const Icon(
                      Icons.close,
                      size: 16,
                      color: Color(0xFF9B1B1B),
                    ),
                  ),
                ],
              ),
            )).toList(),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('Building EditProductPage');
    debugPrint('Current category ID: $_selectedCategoryId');
    debugPrint('Current subcategory ID: $_selectedSubCategoryId');
    debugPrint('Number of categories: ${_categories.length}');
    debugPrint('Number of subcategories: ${_subCategories.length}');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Edit Product',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: false,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _initializeForm,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Basic Information Section
                          const Text(
                            'Basic Information',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildTextField(
                            label: 'Product Name *',
                            controller: _nameController,
                            validator: (value) => value?.isEmpty == true ? 'Product name is required' : null,
                          ),
                          const SizedBox(height: 16),
                          _buildTextField(
                            label: 'Product Code',
                            controller: _codeController,
                          ),
                          const SizedBox(height: 16),
                          _buildTextField(
                            label: 'Description *',
                            controller: _descController,
                            maxLines: 3,
                            validator: (value) => value?.isEmpty == true ? 'Description is required' : null,
                          ),
                          const SizedBox(height: 24),

                          // Category Section
                          const Text(
                            'Category',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int?>(
                            value: _brands.any((brand) => parseInt(brand['id']) == _selectedBrandId)
                                ? _selectedBrandId
                                : null,
                            decoration: InputDecoration(
                              labelText: 'Brand',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('No Brand'),
                              ),
                              ..._brands.map((brand) {
                                final id = parseInt(brand['id']);
                                final name = brand['brand_name']?.toString() ?? 'Brand';
                                return DropdownMenuItem<int?>(
                                  value: id,
                                  child: Text(name),
                                );
                              }).where((item) => item.value != null),
                            ],
                            onChanged: (value) {
                              setState(() {
                                _selectedBrandId = value;
                              });
                            },
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int>(
                            value: _categoryDropdownValue,
                            decoration: InputDecoration(
                              labelText: 'Category *',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                            ),
                            items: _categories.map((category) {
                              try {
                                debugPrint('Creating category dropdown item: id=${category.id}, name=${category.name}');
                                
                                final intId = category.id;
                                final stringName = category.name;
                                
                                return DropdownMenuItem<int>(
                                  value: intId,
                                  child: Text(stringName),
                                );
                              } catch (e) {
                                debugPrint('Error creating category dropdown item: $e for $category');
                                return DropdownMenuItem<int>(
                                  value: 0,
                                  child: Text('Error: ${category.toString()}'),
                                );
                              }
                            }).toList(),
                            onChanged: (value) async {
                              debugPrint('Category selected: $value');
                              if (value != null) {
                                setState(() {
                                  _selectedCategoryId = value;
                                  _selectedSubCategoryId = null;
                                });
                                await _loadSubCategories(value);
                              }
                            },
                            validator: (value) => value == null ? 'Category is required' : null,
                          ),
                          const SizedBox(height: 16),
                          if (_isLoadingSubcategories)
                            const Center(child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 8.0),
                              child: CircularProgressIndicator(),
                            ))
                          else
                            DropdownButtonFormField<int>(
                              value: _subCategoryDropdownValue,
                              decoration: InputDecoration(
                                labelText: 'Sub Category *',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                                enabled: _selectedCategoryId != null,
                              ),
                                                          items: _subCategories.map((subCategory) {
                              debugPrint('Creating subcategory dropdown item: $subCategory');
                              try {
                                final id = subCategory['SUB_CATEGORY_ID'];
                                final name = subCategory['SUB_CATEGORY_NAME'];
                                
                                // Ensure proper type conversion
                                final intId = id is int ? id : int.tryParse(id.toString()) ?? 0;
                                final stringName = name?.toString() ?? 'Unknown';
                                
                                debugPrint('Subcategory ID: $intId (${intId.runtimeType}), Name: $stringName');
                                
                                return DropdownMenuItem<int>(
                                  value: intId,
                                  child: Text(stringName),
                                );
                              } catch (e) {
                                debugPrint('Error creating dropdown item: $e for $subCategory');
                                return DropdownMenuItem<int>(
                                  value: 0,
                                  child: Text('Error: ${subCategory.toString()}'),
                                );
                              }
                            }).toList(),
                              onChanged: _selectedCategoryId == null ? null : (value) {
                                debugPrint('Subcategory selected: $value');
                                if (value != null) {
                                  setState(() {
                                    _selectedSubCategoryId = value;
                                  });
                                }
                              },
                              validator: (value) => value == null ? 'Sub Category is required' : null,
                            ),
                          const SizedBox(height: 24),

                          // Pricing Section
                          const Text(
                            'Pricing',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextField(
                                  label: 'MRP *',
                                  controller: _mrpController,
                                  keyboardType: TextInputType.number,
                                  validator: (value) => value?.isEmpty == true ? 'MRP is required' : null,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: _buildTextField(
                                  label: 'Selling Price *',
                                  controller: _spController,
                                  keyboardType: TextInputType.number,
                                  validator: (value) => value?.isEmpty == true ? 'Selling price is required' : null,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Inventory Section
                          const Text(
                            'Inventory',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextField(
                                  label: 'Quantity on Hand',
                                  controller: _qohController,
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: _buildTextField(
                                  label: 'Reorder Level',
                                  controller: _reorderLevelController,
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Tax Information Section
                          const Text(
                            'Tax Information',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildTextField(
                            label: 'HSN Code',
                            controller: _hsnCodeController,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextField(
                                  label: 'CGST (%)',
                                  controller: _cgstController,
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: _buildTextField(
                                  label: 'SGST (%)',
                                  controller: _sgstController,
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _buildTextField(
                            label: 'IGST (%)',
                            controller: _igstController,
                            keyboardType: TextInputType.number,
                          ),
                          const SizedBox(height: 24),

                          // Manufacturing Details Section
                          const Text(
                            'Manufacturing Details',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildTextField(
                            label: 'Manufactured By',
                            controller: _mfgByController,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: _buildTextField(
                                  label: 'Manufacturing Date',
                                  controller: _mfgDateController,
                                  readOnly: true,
                                  onTap: () => _selectDate(_mfgDateController),
                                  suffixIcon: const Icon(Icons.calendar_today),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: _buildTextField(
                                  label: 'Expiry Date',
                                  controller: _expiryDateController,
                                  readOnly: true,
                                  onTap: () => _selectDate(_expiryDateController),
                                  suffixIcon: const Icon(Icons.calendar_today),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Product Images Section
                          const Text(
                            'Product Images',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildImagePicker('Product Image 1', _prodImage1, _existingImage1, 1, required: true),
                          const SizedBox(height: 16),
                          _buildImagePicker('Product Image 2', _prodImage2, _existingImage2, 2),
                          const SizedBox(height: 16),
                          _buildImagePicker('Product Image 3', _prodImage3, _existingImage3, 3),
                          const SizedBox(height: 24),

                          // Barcode Section
                          const Text(
                            'Barcode',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF9B1B1B),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildDropdown<String>(
                            label: 'Barcode Available',
                            value: _isBarcodeAvailable,
                            items: const [
                              DropdownMenuItem(value: 'Y', child: Text('Yes')),
                              DropdownMenuItem(value: 'N', child: Text('No')),
                            ],
                            onChanged: (value) {
                              setState(() {
                                _isBarcodeAvailable = value ?? 'N';
                              });
                            },
                          ),
                          // Barcodes Section
                          _buildBarcodesSection(),
                          const SizedBox(height: 24),

                          // Product Units Section
                          _buildUnitsList(),
                          const SizedBox(height: 32),

                          // Submit Button
                          SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF9B1B1B),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _isSubmitting ? null : _handleSubmit,
                              child: _isSubmitting
                                  ? const CircularProgressIndicator(color: Colors.white)
                                  : const Text(
                                      'Update Product',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),
    );
  }
} 
