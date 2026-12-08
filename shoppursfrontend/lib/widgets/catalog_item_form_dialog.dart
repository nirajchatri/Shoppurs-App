import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class CatalogItemFormResult {
  final String name;
  final int? categoryId;
  final File? imageFile;
  final bool isShow;

  const CatalogItemFormResult({
    required this.name,
    this.categoryId,
    this.imageFile,
    this.isShow = true,
  });
}

class CatalogDropdownOption {
  final int id;
  final String label;

  const CatalogDropdownOption({
    required this.id,
    required this.label,
  });
}

Future<CatalogItemFormResult?> showCatalogItemFormDialog({
  required BuildContext context,
  required String title,
  required String nameLabel,
  String? initialName,
  String? initialImageUrl,
  bool requireImage = true,
  bool showNameField = true,
  bool showVisibilityToggle = true,
  bool initialIsShow = true,
  List<CatalogDropdownOption>? categoryOptions,
  int? initialCategoryId,
  String categoryLabel = 'Parent Category',
}) {
  return showDialog<CatalogItemFormResult>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _CatalogItemFormDialog(
      title: title,
      nameLabel: nameLabel,
      initialName: initialName,
      initialImageUrl: initialImageUrl,
      requireImage: requireImage,
      showNameField: showNameField,
      showVisibilityToggle: showVisibilityToggle,
      initialIsShow: initialIsShow,
      categoryOptions: categoryOptions,
      initialCategoryId: initialCategoryId,
      categoryLabel: categoryLabel,
    ),
  );
}

class _CatalogItemFormDialog extends StatefulWidget {
  final String title;
  final String nameLabel;
  final String? initialName;
  final String? initialImageUrl;
  final bool requireImage;
  final bool showNameField;
  final bool showVisibilityToggle;
  final bool initialIsShow;
  final List<CatalogDropdownOption>? categoryOptions;
  final int? initialCategoryId;
  final String categoryLabel;

  const _CatalogItemFormDialog({
    required this.title,
    required this.nameLabel,
    this.initialName,
    this.initialImageUrl,
    required this.requireImage,
    this.showNameField = true,
    this.showVisibilityToggle = true,
    this.initialIsShow = true,
    this.categoryOptions,
    this.initialCategoryId,
    required this.categoryLabel,
  });

  @override
  State<_CatalogItemFormDialog> createState() => _CatalogItemFormDialogState();
}

class _CatalogItemFormDialogState extends State<_CatalogItemFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _imagePicker = ImagePicker();
  File? _selectedImage;
  int? _selectedCategoryId;
  bool _isPicking = false;
  late bool _isShow;

  @override
  void initState() {
    super.initState();
    _nameController.text = widget.initialName ?? '';
    _isShow = widget.initialIsShow;
    _selectedCategoryId = widget.initialCategoryId ??
        (widget.categoryOptions?.isNotEmpty == true
            ? widget.categoryOptions!.first.id
            : null);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    setState(() => _isPicking = true);
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1000,
        maxHeight: 1000,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      if (picked != null) {
        setState(() => _selectedImage = File(picked.path));
      }
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
      }
    }
  }

  Future<void> _showImageSourceSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Upload Image',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _SourceButton(
                    icon: Icons.camera_alt,
                    label: 'Camera',
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _pickImage(ImageSource.camera);
                    },
                  ),
                  _SourceButton(
                    icon: Icons.photo_library,
                    label: 'Gallery',
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _pickImage(ImageSource.gallery);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (widget.showNameField && !_formKey.currentState!.validate()) return;

    final hasExistingImage =
        widget.initialImageUrl != null && widget.initialImageUrl!.isNotEmpty;
    if (widget.requireImage && _selectedImage == null && !hasExistingImage) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please upload an image'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (widget.categoryOptions != null && _selectedCategoryId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please select a ${widget.categoryLabel.toLowerCase()}'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    Navigator.pop(
      context,
      CatalogItemFormResult(
        name: widget.showNameField ? _nameController.text.trim() : 'Advertisement',
        categoryId: _selectedCategoryId,
        imageFile: _selectedImage,
        isShow: _isShow,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasExistingImage =
        widget.initialImageUrl != null && widget.initialImageUrl!.isNotEmpty;

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.categoryOptions != null) ...[
                  DropdownButtonFormField<int>(
                    value: _selectedCategoryId,
                    decoration: InputDecoration(
                      labelText: widget.categoryLabel,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: widget.categoryOptions!
                        .map(
                          (option) => DropdownMenuItem<int>(
                            value: option.id,
                            child: Text(option.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _selectedCategoryId = value),
                    validator: (value) =>
                        value == null ? 'Please select ${widget.categoryLabel.toLowerCase()}' : null,
                  ),
                  const SizedBox(height: 16),
                ],
                if (widget.showNameField) ...[
                  TextFormField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: widget.nameLabel,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.length < 2) {
                        return 'Enter at least 2 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                if (widget.showVisibilityToggle) ...[
                  Row(
                    children: [
                      const Text(
                        'Visibility',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _VisibilityChip(
                              label: 'Show',
                              selected: _isShow,
                              onTap: () => setState(() => _isShow = true),
                            ),
                            _VisibilityChip(
                              label: 'Hide',
                              selected: !_isShow,
                              onTap: () => setState(() => _isShow = false),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                GestureDetector(
                  onTap: _isPicking ? null : _showImageSourceSheet,
                  child: Container(
                    width: double.infinity,
                    height: 160,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: _isPicking
                        ? const Center(child: CircularProgressIndicator())
                        : _selectedImage != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.file(
                                  _selectedImage!,
                                  fit: BoxFit.cover,
                                  width: double.infinity,
                                  height: 160,
                                ),
                              )
                            : hasExistingImage
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.network(
                                      widget.initialImageUrl!,
                                      fit: BoxFit.cover,
                                      width: double.infinity,
                                      height: 160,
                                      errorBuilder: (context, error, stackTrace) =>
                                          _ImagePlaceholder(
                                        requireImage: widget.requireImage,
                                      ),
                                    ),
                                  )
                                : _ImagePlaceholder(requireImage: widget.requireImage),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF9B1B1B),
            foregroundColor: Colors.white,
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  final bool requireImage;

  const _ImagePlaceholder({required this.requireImage});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.add_a_photo_outlined, size: 36, color: Color(0xFF9B1B1B)),
        const SizedBox(height: 8),
        Text(
          requireImage ? 'Tap to upload image' : 'Tap to change image',
          style: TextStyle(color: Colors.grey.shade700),
        ),
      ],
    );
  }
}

class _SourceButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SourceButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFF9B1B1B).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: const Color(0xFF9B1B1B)),
            ),
            const SizedBox(height: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _VisibilityChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _VisibilityChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF9B1B1B) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.black87,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}
