import 'package:flutter/material.dart';
import '../../services/brand_service.dart';
import '../../services/store_catalog_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/catalog_item_form_dialog.dart';

class BrandManagementPage extends StatefulWidget {
  const BrandManagementPage({Key? key}) : super(key: key);

  @override
  State<BrandManagementPage> createState() => _BrandManagementPageState();
}

class _BrandManagementPageState extends State<BrandManagementPage> {
  final BrandService _brandService = BrandService();
  final StoreCatalogService _catalogService = StoreCatalogService();

  List<Map<String, dynamic>> _brands = [];
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBrands();
  }

  String _brandName(Map<String, dynamic> brand) {
    return (brand['brand_name'] ?? brand['BRAND_NAME'] ?? brand['name'] ?? '').toString();
  }

  int _brandId(Map<String, dynamic> brand) {
    return parseInt(brand['id'] ?? brand['BRAND_ID'] ?? brand['brand_id']) ?? 0;
  }

  String _brandImage(Map<String, dynamic> brand) {
    return mediaUrl(
      brand['image_url'] ?? brand['BRAND_IMAGE'] ?? brand['IMAGE'] ?? brand['image'],
      folder: 'brands',
    );
  }

  bool _brandIsShow(Map<String, dynamic> brand) {
    final raw = brand['is_show'] ?? brand['IS_SHOW'] ?? 1;
    return raw == true || raw == 1 || raw.toString() == '1';
  }

  Future<void> _loadBrands() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _brandService.getBrands(
      context: context,
      includeHidden: true,
    );
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (result['success'] == true) {
        _brands = List<Map<String, dynamic>>.from(result['data'] ?? []);
      } else {
        _brands = [];
        _error = result['message'] ?? 'Failed to load brands';
      }
    });
  }

  Future<void> _createBrand() async {
    final form = await showCatalogItemFormDialog(
      context: context,
      title: 'Add Store Brand',
      nameLabel: 'Brand Name',
      requireImage: true,
    );
    if (form == null || form.imageFile == null) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.createBrand(
      brandName: form.name,
      imageFile: form.imageFile!,
      isShow: form.isShow,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Brand created' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );

    if (result['success'] == true) {
      await _loadBrands();
    }
  }

  Future<void> _editBrand(Map<String, dynamic> brand) async {
    final form = await showCatalogItemFormDialog(
      context: context,
      title: 'Edit Store Brand',
      nameLabel: 'Brand Name',
      initialName: _brandName(brand),
      initialImageUrl: _brandImage(brand),
      initialIsShow: _brandIsShow(brand),
      requireImage: false,
    );
    if (form == null) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.updateBrand(
      brandId: _brandId(brand),
      brandName: form.name,
      imageFile: form.imageFile,
      isShow: form.isShow,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Brand updated' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );

    if (result['success'] == true) {
      await _loadBrands();
    }
  }

  void _showOptions(Map<String, dynamic> brand) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      _brandImage(brand),
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.image_not_supported, size: 50, color: Colors.grey),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      _brandName(brand),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.edit, color: Color(0xFF9B1B1B)),
                title: const Text('Edit Brand'),
                subtitle: const Text('Update name and logo'),
                onTap: () {
                  Navigator.pop(context);
                  _editBrand(brand);
                },
              ),
            ],
          ),
        ),
      ),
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
          'Store Brands',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.black),
            onPressed: _isSaving ? null : _loadBrands,
          ),
        ],
      ),
      body: Stack(
        children: [
          _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : _brands.isEmpty
                      ? const Center(child: Text('No brands found'))
                      : Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.storefront_outlined,
                                    color: Color(0xFF9B1B1B),
                                    size: 24,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${_brands.length} Brands',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF9B1B1B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: RefreshIndicator(
                                onRefresh: _loadBrands,
                                child: GridView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 16,
                                    crossAxisSpacing: 16,
                                    childAspectRatio: 0.78,
                                  ),
                                  itemCount: _brands.length,
                                  itemBuilder: (context, index) {
                                    final brand = _brands[index];
                                    return GestureDetector(
                                      onTap: () => _showOptions(brand),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(16),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.08),
                                              blurRadius: 8,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: Column(
                                          children: [
                                            Expanded(
                                              flex: 3,
                                              child: Container(
                                                margin: const EdgeInsets.all(12),
                                                child: ClipRRect(
                                                  borderRadius: BorderRadius.circular(12),
                                                  child: Image.network(
                                                    _brandImage(brand),
                                                    width: double.infinity,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (context, error, stackTrace) =>
                                                        const Icon(
                                                      Icons.image_not_supported,
                                                      size: 24,
                                                      color: Colors.grey,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Padding(
                                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                              child: Text(
                                                _brandName(brand),
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
          if (_isSaving)
            Container(
              color: Colors.black26,
              child: const Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF9B1B1B)),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFF9B1B1B),
        onPressed: _isSaving ? null : _createBrand,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}
