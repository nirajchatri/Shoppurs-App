import 'package:flutter/material.dart';
import '../../models/category_model.dart';
import '../../models/subcategory_model.dart';
import '../../services/category_service.dart';
import '../../services/store_catalog_service.dart';
import '../../widgets/catalog_item_form_dialog.dart';

class SubCategoryManagementPage extends StatefulWidget {
  const SubCategoryManagementPage({Key? key}) : super(key: key);

  @override
  State<SubCategoryManagementPage> createState() => _SubCategoryManagementPageState();
}

class _SubCategoryManagementPageState extends State<SubCategoryManagementPage> {
  final CategoryService _categoryService = CategoryService();
  final StoreCatalogService _catalogService = StoreCatalogService();

  List<Category> _categories = [];
  List<SubCategory> _subCategories = [];
  int? _selectedCategoryId;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _categoryService.getCategories(
      context: context,
      includeHidden: true,
    );
    if (!mounted) return;

    if (result['success'] != true) {
      setState(() {
        _isLoading = false;
        _error = result['message'] ?? 'Failed to load categories';
      });
      return;
    }

    final categories = List<Category>.from(result['data'] ?? []);
    final selectedId = _selectedCategoryId ??
        (categories.isNotEmpty ? categories.first.id : null);

    setState(() {
      _categories = categories;
      _selectedCategoryId = selectedId;
    });

    if (selectedId != null) {
      await _loadSubCategories(selectedId);
    } else {
      setState(() {
        _isLoading = false;
        _subCategories = [];
      });
    }
  }

  Future<void> _loadSubCategories(int categoryId) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _categoryService.getSubCategoriesByCategoryId(
      categoryId,
      context: context,
      includeHidden: true,
    );

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (result['success'] == true) {
        _subCategories = List<SubCategory>.from(result['data'] ?? []);
      } else {
        _subCategories = [];
        _error = result['message'] ?? 'Failed to load sub categories';
      }
    });
  }

  List<CatalogDropdownOption> get _categoryOptions => _categories
      .map((category) => CatalogDropdownOption(id: category.id, label: category.name))
      .toList();

  Future<void> _createSubCategory() async {
    if (_categories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Create a store category first'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final form = await showCatalogItemFormDialog(
      context: context,
      title: 'Add Store Sub Category',
      nameLabel: 'Sub Category Name',
      requireImage: true,
      categoryOptions: _categoryOptions,
      initialCategoryId: _selectedCategoryId,
    );
    if (form == null || form.imageFile == null || form.categoryId == null) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.createSubCategory(
      subCategoryName: form.name,
      categoryId: form.categoryId!,
      imageFile: form.imageFile!,
      isShow: form.isShow,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Sub category created' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );

    if (result['success'] == true) {
      setState(() => _selectedCategoryId = form.categoryId);
      await _loadSubCategories(form.categoryId!);
    }
  }

  Future<void> _editSubCategory(SubCategory subCategory) async {
    final form = await showCatalogItemFormDialog(
      context: context,
      title: 'Edit Store Sub Category',
      nameLabel: 'Sub Category Name',
      initialName: subCategory.name,
      initialImageUrl: subCategory.imageUrl,
      initialIsShow: subCategory.isShow,
      requireImage: false,
      categoryOptions: _categoryOptions,
      initialCategoryId: subCategory.categoryId,
    );
    if (form == null || form.categoryId == null) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.updateSubCategory(
      subCategoryId: subCategory.id,
      subCategoryName: form.name,
      categoryId: form.categoryId!,
      imageFile: form.imageFile,
      isShow: form.isShow,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Sub category updated' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );

    if (result['success'] == true) {
      setState(() => _selectedCategoryId = form.categoryId);
      await _loadSubCategories(form.categoryId!);
    }
  }

  void _showOptions(SubCategory subCategory) {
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
                      subCategory.imageUrl,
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
                      subCategory.name,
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
                title: const Text('Edit Sub Category'),
                subtitle: const Text('Update name, category, and image'),
                onTap: () {
                  Navigator.pop(context);
                  _editSubCategory(subCategory);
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
          'Store Sub Category',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.black),
            onPressed: _isSaving ? null : _loadCategories,
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (_categories.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: DropdownButtonFormField<int>(
                    value: _selectedCategoryId,
                    decoration: InputDecoration(
                      labelText: 'Filter by Category',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: _categories
                        .map(
                          (category) => DropdownMenuItem<int>(
                            value: category.id,
                            child: Text(category.name),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _selectedCategoryId = value);
                      _loadSubCategories(value);
                    },
                  ),
                ),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Colors.red),
                              textAlign: TextAlign.center,
                            ),
                          )
                        : _subCategories.isEmpty
                            ? const Center(child: Text('No sub categories found'))
                            : RefreshIndicator(
                                onRefresh: () async {
                                  if (_selectedCategoryId != null) {
                                    await _loadSubCategories(_selectedCategoryId!);
                                  }
                                },
                                child: GridView.builder(
                                  padding: const EdgeInsets.all(16),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 16,
                                    crossAxisSpacing: 16,
                                    childAspectRatio: 0.78,
                                  ),
                                  itemCount: _subCategories.length,
                                  itemBuilder: (context, index) {
                                    final item = _subCategories[index];
                                    return GestureDetector(
                                      onTap: () => _showOptions(item),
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
                                                    item.imageUrl,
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
                                                item.name,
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
        onPressed: _isSaving ? null : _createSubCategory,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}
