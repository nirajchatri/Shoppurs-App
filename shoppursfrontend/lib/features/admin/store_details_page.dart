import 'package:flutter/material.dart';
import '../../services/store_catalog_service.dart';

class StoreDetailsPage extends StatefulWidget {
  const StoreDetailsPage({Key? key}) : super(key: key);

  @override
  State<StoreDetailsPage> createState() => _StoreDetailsPageState();
}

class _StoreDetailsPageState extends State<StoreDetailsPage> {
  final StoreCatalogService _catalogService = StoreCatalogService();
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _taglineController = TextEditingController();
  final _deliveryController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _taglineController.dispose();
    _deliveryController.dispose();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _catalogService.fetchStoreDetails();
    if (!mounted) return;

    if (result['success'] == true) {
      final data = Map<String, dynamic>.from(result['data'] ?? {});
      _nameController.text = (data['store_name'] ?? '').toString();
      _taglineController.text = (data['store_tagline'] ?? '').toString();
      _deliveryController.text = (data['delivering_time'] ?? '').toString();
      setState(() => _isLoading = false);
    } else {
      setState(() {
        _isLoading = false;
        _error = result['message'] ?? 'Failed to load store details';
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.updateStoreDetails(
      storeName: _nameController.text.trim(),
      storeTagline: _taglineController.text.trim(),
      deliveringTime: _deliveryController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Store details saved' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );
  }

  InputDecoration _decoration(String label) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
          'Store Details',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _loadDetails,
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF9B1B1B)),
                        child: const Text('Retry', style: TextStyle(color: Colors.white)),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xFF9B1B1B).withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF9B1B1B).withValues(alpha: 0.15),
                            ),
                          ),
                          child: const Text(
                            'These values appear in the Products screen header: store name, tagline, and delivering time.',
                            style: TextStyle(height: 1.4),
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _nameController,
                          decoration: _decoration('Store Name'),
                          validator: (value) =>
                              (value == null || value.trim().length < 2) ? 'Enter store name' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _taglineController,
                          decoration: _decoration('Store Tagline'),
                          validator: (value) =>
                              (value == null || value.trim().length < 2) ? 'Enter store tagline' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _deliveryController,
                          decoration: _decoration('Delivering Time'),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty) ? 'Enter delivering time' : null,
                        ),
                        const SizedBox(height: 28),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _isSaving ? null : _save,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF9B1B1B),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: _isSaving
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                    ),
                                  )
                                : const Text(
                                    'Save Store Details',
                                    style: TextStyle(fontWeight: FontWeight.w600),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
    );
  }
}
