import 'package:flutter/material.dart';
import '../../services/advertising_service.dart';
import '../../services/store_catalog_service.dart';
import '../../utils/app_utils.dart';
import '../../widgets/catalog_item_form_dialog.dart';

class AdvertisementManagementPage extends StatefulWidget {
  const AdvertisementManagementPage({Key? key}) : super(key: key);

  @override
  State<AdvertisementManagementPage> createState() => _AdvertisementManagementPageState();
}

class _AdvertisementManagementPageState extends State<AdvertisementManagementPage> {
  final AdvertisingService _advertisingService = AdvertisingService();
  final StoreCatalogService _catalogService = StoreCatalogService();

  List<Map<String, dynamic>> _ads = [];
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAds();
  }

  int _adId(Map<String, dynamic> ad) => parseInt(ad['id'] ?? ad['ADV_ID']) ?? 0;

  String _adImage(Map<String, dynamic> ad) {
    return mediaUrl(
      ad['image_url'] ?? ad['ADV_IMAGE'] ?? ad['IMAGE'] ?? ad['image'],
      folder: 'advertising',
    );
  }

  bool _adIsShow(Map<String, dynamic> ad) {
    final raw = ad['is_show'] ?? ad['IS_SHOW'] ?? 1;
    return raw == true || raw == 1 || raw.toString() == '1';
  }

  Future<void> _loadAds() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final result = await _advertisingService.getAdvertising(
      context: context,
      includeHidden: true,
    );
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (result['success'] == true) {
        _ads = List<Map<String, dynamic>>.from(result['data'] ?? []);
      } else {
        _ads = [];
        _error = result['message'] ?? 'Failed to load advertisements';
      }
    });
  }

  Future<void> _createAd() async {
    final form = await showCatalogItemFormDialog(
      context: context,
      title: 'Add Advertisement',
      nameLabel: 'Label',
      showNameField: false,
      requireImage: true,
    );
    if (form == null || form.imageFile == null) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.createAdvertisement(
      imageFile: form.imageFile!,
      isShow: form.isShow,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Advertisement uploaded' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );

    if (result['success'] == true) {
      await _loadAds();
    }
  }

  Future<void> _editAd(Map<String, dynamic> ad) async {
    final form = await showCatalogItemFormDialog(
      context: context,
      title: 'Update Advertisement',
      nameLabel: 'Label',
      showNameField: false,
      initialImageUrl: _adImage(ad),
      initialIsShow: _adIsShow(ad),
      // Keep existing image if user only changes visibility.
      requireImage: false,
    );
    if (form == null) return;

    setState(() => _isSaving = true);
    final result = await _catalogService.updateAdvertisement(
      advertisementId: _adId(ad),
      imageFile: form.imageFile,
      isShow: form.isShow,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['message'] ?? (result['success'] == true ? 'Advertisement updated' : 'Failed')),
        backgroundColor: result['success'] == true ? Colors.green : Colors.red,
      ),
    );

    if (result['success'] == true) {
      await _loadAds();
    }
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
          'Store Advertisement',
          style: TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.black),
            onPressed: _isSaving ? null : _loadAds,
          ),
        ],
      ),
      body: Stack(
        children: [
          _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
                  : _ads.isEmpty
                      ? const Center(child: Text('No advertisements found'))
                      : Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  const Icon(Icons.campaign_outlined, color: Color(0xFF9B1B1B)),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${_ads.length} Advertisements',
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
                                onRefresh: _loadAds,
                                child: GridView.builder(
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 16,
                                    crossAxisSpacing: 16,
                                    childAspectRatio: 0.9,
                                  ),
                                  itemCount: _ads.length,
                                  itemBuilder: (context, index) {
                                    final ad = _ads[index];
                                    return GestureDetector(
                                      onTap: () => _editAd(ad),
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
                                        padding: const EdgeInsets.all(12),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(12),
                                          child: Image.network(
                                            _adImage(ad),
                                            fit: BoxFit.cover,
                                            width: double.infinity,
                                            errorBuilder: (context, error, stackTrace) =>
                                                const Icon(Icons.image_not_supported, color: Colors.grey),
                                          ),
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
        onPressed: _isSaving ? null : _createAd,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}
